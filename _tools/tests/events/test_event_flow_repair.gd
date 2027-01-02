## ===== Live E/Enter confirmation across independent physics frames =====
extends "res://_tools/tests/support/test_harness.gd"
var rewards: Script
var route_script: Script
var gs: Node
var room: Node2D
var controller: Node
var snapshots: Array[Dictionary] = []
var current_case: String = ""
const OUTPUT: String = "D:/myproject/_artifacts/event_flow_repair/live_flow.json"

## Wait for genuine autoload startup and cap the whole diagnostic at 180 seconds.
func _initialize() -> void:
	_run.call_deferred()
	create_timer(180.0, true, false, true).timeout.connect(_timeout)

## Retain failed observations without hanging later cases.
## Save all captured state before returning a nonzero timeout result.
func _timeout() -> void:
	print("EVENT_LIVE_CONFIRM_TIMEOUT: " + current_case)
	_write_evidence()
	await _shutdown(2)

## Keep evidence outside the project tree.
func _write_evidence() -> void:
	var file: FileAccess = FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"checks":checks,"failures":failures,"snapshots":snapshots}, "\t"))

## Record live controller, target, movement, title, and UI state together.
func trace(label: String) -> void:
	if controller == null or not is_instance_valid(controller) or not controller.is_inside_tree():
		return
	var actor: Node2D = controller.call("controlled_actor") as Node2D
	var target: Dictionary = controller.call("interaction_target")
	var manager: Node = room.get_node_or_null("MainlineSquad")
	var ui: Node = room.get_node_or_null("UI")
	var row: Dictionary = {"case":current_case,"label":label,"frame":Engine.get_physics_frames(),"pending":controller.get("pending_action"),"left":controller.get("pending_left"),"target":target.get("action",""),"position":str(actor.global_position) if actor != null else "none","cinematic":manager.get("cinematic") if manager != null else false,"title":ui.get("level_intro_playing") if ui != null else false,"ui_state":ui.get("_game_state") if ui != null else -1,"paused":paused,"prompt":controller.get("prompt").get("text"),"combat":controller.call("combat_is_active")}
	snapshots.append(row)
	print("EVENT_LIVE_TRACE " + JSON.stringify(row))

## Move to a real prop, then permit collisions and teammate movement to settle.
func approach(action: String) -> bool:
	for entry: Dictionary in controller.get("props"):
		if str(entry["action"]) == action:
			var actor: Node2D = controller.call("controlled_actor") as Node2D
			actor.global_position = (entry["node"] as Node2D).global_position + (Vector2(0,20) if "--below" in OS.get_cmdline_user_args() else Vector2(0,-20))
			for frame: int in range(8):
				await physics_frame
			trace("approach " + action)
			return true
	check(false,"missing physical prop " + action)
	return false

## Send native viewport key press/release events, with real frame gaps.
func tap(code: Key, echo: bool = false) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	event.echo = echo
	root.push_input(event)
	trace("press %s echo=%s" % [OS.get_keycode_string(code),str(echo)])
	for frame: int in range(2):
		await physics_frame
	var release: InputEventKey = InputEventKey.new()
	release.keycode = code
	release.physical_keycode = code
	release.pressed = false
	root.push_input(release)
	for frame: int in range(8):
		await physics_frame
	trace("settled " + OS.get_keycode_string(code))

## Load authored scenes and wait for their genuine title and squad initialization.
func enter(path: String) -> bool:
	paused = false
	gs.call("reset_run")
	gs.set("kingslayer_unlocked",true)
	gs.set("skullshatterer_unlocked",true)
	gs.set("collectibles",{"C001":1,"C005":1,"C034":1} if path.contains("exchange") else {})
	gs.set("originium_ingots",100)
	check(change_scene_to_file(path) == OK,"authored room loaded")
	await scene_changed
	room = current_scene as Node2D
	controller = room.get_node_or_null("Chapter4Event")
	for frame: int in range(480):
		await physics_frame
		controller = room.get_node_or_null("Chapter4Event")
		var manager: Node = room.get_node_or_null("MainlineSquad")
		var ui: Node = room.get_node_or_null("UI")
		if controller != null and manager != null and not bool(manager.get("cinematic")) and not bool(ui.get("level_intro_playing")) and not (manager.get("members") as Array).is_empty():
			trace("genuine ready")
			return true
	check(false,"room did not finish genuine initialization in eight seconds")
	return false

## 二次确认使用真实按下释放，不调用事件处理方法。
func confirm(action: String, code: Key) -> void:
	check(await approach(action),"physical action exists")
	await tap(code)
	check(str(controller.get("pending_action")) == action,"first press survives physics frames")
	await tap(code)

## 标题结束后一帧可能接正式路线剧情，连续十帧处于可操作状态才发送真实按键。
func settle() -> void:
	var ready_frames: int = 0
	for frame: int in range(1800):
		await physics_frame
		if room != current_scene:
			ready_frames = 0
		room = current_scene as Node2D
		if room == null:
			continue
		controller = room.get_node_or_null("Chapter4Event")
		var ui: Node = room.get_node_or_null("UI")
		var squad: Node = room.get_node_or_null("MainlineSquad")
		if squad == null or bool(squad.get("cinematic")) or bool(ui.get("level_intro_playing")) or room.has_node("CampaignDialogue"):
			ready_frames = 0
			continue
		ready_frames += 1
		if ready_frames >= 10:
			return
	check(false,"scene settled before timeout")

## 键盘领取搜刮列表与冻结效果，二次领取必须被拒绝。
func claim_all() -> void:
	var loot: Node = room.get_node("Chapter4LootUI")
	var key: String = str(loot.get("room_key"))
	check(str(loot.get("phase")) == "list","event opens existing loot panel")
	for ordinal: int in range(12):
		var pending: bool = false
		for item: Dictionary in rewards.items(key):
			if not bool(item["claimed"]) and not bool(item["abandoned"]):
				pending = true
		if not pending:
			break
		await tap(KEY_ENTER)
	for item: Dictionary in rewards.items(key):
		check(bool(item["claimed"]),"keyboard claimed " + str(item["kind"]))
		check(not rewards.claim_item(key,str(item["id"])),"duplicate item rejected")
		if item["kind"] == "effect":
			check(not rewards.claim_effect(key,str(item["id"]),str(item.get("selected_effect",""))),"duplicate effect rejected")
	loot.call("close_loot")

## 搜索一条真实可重放事件路线，不伪造visited或depth。
func event_route(id: String) -> Dictionary:
	for seed_value: int in range(1000):
		var route: RefCounted = route_script.new()
		route.start(seed_value)
		for depth: int in range(10):
			var choices: Array[Dictionary] = route.choices()
			if choices.is_empty():
				break
			var selected: String = str(choices[0]["id"])
			for option: Dictionary in choices:
				if str(option["id"]) == id:
					selected = id
			route.choose(selected)
			if selected == id:
				return route.capture()
	return {}

## 覆盖直达和正式路线的E/Enter，真实切入高难图并保持路线深度。
func dispute_cases() -> void:
	for code: Key in [KEY_E,KEY_ENTER]:
		for formal: bool in [false,true]:
			current_case = "dispute %s formal=%s" % [OS.get_keycode_string(code),str(formal)]
			await enter("res://scene/chapter4/chapter4_event_dispute.tscn")
			var snapshot: Dictionary = {}
			if formal:
				snapshot = event_route("event_dispute")
				check(not snapshot.is_empty(),"found formal event route")
				gs.set("chapter4_route_state",snapshot)
				reload_current_scene()
				await settle()
			check(bool(room.get("standalone_preview")) != formal,"correct route mode")
			await confirm("danger",code)
			await settle()
			check(str(room.get("descriptor").get("tier","")) == "extreme","actual high difficulty scene entered")
			if formal:
				check(int(gs.get("chapter4_route_state")["depth"]) == int(snapshot["depth"]),"replacement preserves route depth")
				check(not bool(room.get("standalone_preview")),"replacement restores formal route")

## 当前主控直接开战，胜利奖励只生成一次并走搜刮键盘领取。
func duel_cases() -> void:
	for index: int in range(3):
		current_case = "duel tier %d" % index
		await enter("res://scene/chapter4/chapter4_event_duel.tscn")
		var manager: Node = room.get_node("MainlineSquad")
		manager.call("_select_member",1)
		var role: String = str(gs.get("squad_controlled_role"))
		await confirm("opponent:%d" % index,KEY_E if index == 0 else KEY_ENTER)
		var combat: Node = controller.get("combat")
		check(bool(combat.get("active")),"opponent confirm starts battle immediately")
		check(str(gs.get("squad_controlled_role")) == role,"current controlled character fights")
		check(not str(controller.call("_description","opponent:%d" % index)).contains("限时"),"prompt does not disclose timer")
		for enemy: Node in combat.get("enemies"):
			enemy.set("current_hp",0.0)
		for frame: int in range(6):
			await physics_frame
		await claim_all()

## 交易与许愿先扣代价，获得物品经搜刮领取而非即时入包。
func transaction_cases() -> void:
	for kind: String in ["exchange","wish"]:
		current_case = kind
		await enter("res://scene/events/floor2_event_wish.tscn" if kind == "wish" else "res://scene/chapter4/chapter4_event_exchange.tscn")
		await confirm("wish:0" if kind == "wish" else "exchange:0",KEY_ENTER)
		check((gs.get("collectibles") as Dictionary).size() == (0 if kind == "wish" else 2),"new collectible waits in loot")
		await claim_all()

## 独立伏击战场保持路线，重试留在战场，清场返回原事件且不重复发奖。
func ambush_case() -> void:
	current_case = "ambush route return"
	await enter("res://scene/chapter4/chapter4_event_ambush.tscn")
	var snapshot: Dictionary = event_route("event_ambush")
	check(not snapshot.is_empty(),"found ambush formal route")
	gs.set("chapter4_route_state",snapshot)
	reload_current_scene()
	await settle()
	await confirm("rescue",KEY_ENTER)
	await physics_frame
	var trap: Node = room.get_node_or_null("CampaignDialogue")
	check(trap != null,"rescue plays the girl's trap line before battle")
	if trap != null:
		var panel_text: String = ""
		for label: Node in trap.find_children("*","Label",true,false):
			panel_text += str((label as Label).text)
		check(panel_text.contains("他们上当了，兄弟们快上！") and panel_text.contains("少女"),"trap line spoken by the girl")
	check(room.scene_file_path.ends_with("chapter4_event_ambush.tscn"),"battle waits for the line to finish")
	for frame: int in range(900):
		await physics_frame
		if current_scene != null and current_scene.scene_file_path.ends_with("_ambush_battle.tscn"):
			break
	var intro_seen: bool = false
	for frame: int in range(60):
		await physics_frame
		var battle_ui: Node = current_scene.get_node_or_null("UI") if current_scene != null else null
		if battle_ui != null and bool(battle_ui.get("level_intro_playing")):
			intro_seen = true
			break
	check(intro_seen,"battlefield plays its own title")
	await settle()
	check(room.scene_file_path.ends_with("_ambush_battle.tscn"),"rescue changes to independent battle scene")
	check(room.get("map_size") == Vector2i(24,24),"battle map is 24 by 24")
	check(bool(controller.call("combat_is_active")),"independent room starts enemies")
	gs.call("restore_room_checkpoint")
	reload_current_scene()
	await settle()
	check(bool(controller.call("combat_is_active")),"retry restarts ambush")
	for enemy: Node in controller.get("combat").get("enemies"):
		enemy.set("current_hp",0.0)
	await settle()
	check(room.scene_file_path.ends_with("chapter4_event_ambush.tscn"),"victory returns to original event room")
	check(int(gs.get("chapter4_route_state")["depth"]) == int(snapshot["depth"]),"return does not consume route step")
	await claim_all()
	var key: String = str(controller.get("key"))
	var count_before: int = rewards.items(key).size()
	reload_current_scene()
	await settle()
	check(not bool(controller.call("combat_is_active")),"return retry never restarts resolved ambush")
	check(rewards.items(key).size() == count_before,"retry never duplicates loot")

## 新需求专项入口；旧测试中角色牌和即时发奖断言不再沿用。
func _run() -> void:
	gs = root.get_node("GameState")
	rewards = load("res://scene/chapter4/chapter4_rewards.gd")
	route_script = load("res://scene/chapter4/chapter4_route.gd")
	await dispute_cases()
	await duel_cases()
	await transaction_cases()
	if FileAccess.file_exists("res://scene/chapter4/chapter4_event_ambush_battle.tscn"):
		await ambush_case()
	_write_evidence()
	print("EVENT_FLOW_RESULT checks=%d failures=%d" % [checks,failures])
	await _shutdown(1 if failures else 0)

## 关卡场景（音频、补间、队伍）仍存活时直接 quit 会偶发
## "ObjectDB instances leaked / resources still in use"：先释放场景、停掉音频，等释放落地再退出。
func _shutdown(code: int) -> void:
	if current_scene != null and is_instance_valid(current_scene):
		current_scene.queue_free()
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		(channel as AudioStreamPlayer).stop()
		(channel as AudioStreamPlayer).stream = null
	await process_frame
	await physics_frame
	await create_timer(0.4, true, false, true).timeout
	await process_frame
	quit(code)
