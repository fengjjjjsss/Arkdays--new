## ===== Live E/Enter confirmation across independent physics frames =====
extends "res://_tools/tests/support/test_harness.gd"
var gs: Node
var room: Node2D
var controller: Node
var snapshots: Array[Dictionary] = []
var current_case: String = ""
const OUTPUT: String = "D:/myproject/_artifacts/event_art_revision/live_confirmation.json"

## Wait for genuine autoload startup and cap the whole diagnostic at 110 seconds.
func _initialize() -> void:
	_run.call_deferred()
	create_timer(110.0, true, false, true).timeout.connect(_timeout)

## Retain failed observations without hanging later cases.
## Save all captured state before returning a nonzero timeout result.
func _timeout() -> void:
	print("EVENT_LIVE_CONFIRM_TIMEOUT: " + current_case)
	_write_evidence()
	quit(2)

## Keep evidence outside the project tree.
func _write_evidence() -> void:
	var file: FileAccess = FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"checks":checks,"failures":failures,"snapshots":snapshots}, "\t"))

## Record live controller, target, movement, title, and UI state together.
func trace(label: String) -> void:
	if controller == null or not is_instance_valid(controller):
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

## Echoes cannot confirm, and Esc or walking away cancels a pending confirmation.
func cancel_cases(action: String, code: Key) -> void:
	if not await approach(action):
		return
	await tap(code)
	check(str(controller.get("pending_action")) == action,"first press survives later physics frames")
	await tap(code,true)
	check(str(controller.get("pending_action")) == action,"held-key echo cannot confirm")
	if not str(controller.get("pending_action")).is_empty():
		await tap(KEY_ESCAPE)
		check(str(controller.get("pending_action")).is_empty() and not paused,"Esc cancels confirmation without pause")
	await tap(code)
	var actor: Node2D = controller.call("controlled_actor") as Node2D
	actor.global_position += Vector2(42,0)
	for frame: int in range(8):
		await physics_frame
	trace("walked away")
	check(str(controller.get("pending_action")).is_empty(),"walking away cancels confirmation")

## Confirm with two separate native input edges while the world continues to run.
func confirm(action: String, code: Key) -> void:
	if not await approach(action):
		return
	await tap(code)
	check(str(controller.get("pending_action")) == action,"first action awaits a second edge")
	if current_case == "wish/E":
		await create_timer(6.2,true,false,true).timeout
		check(str(controller.get("pending_action")) == action,"reading beyond five seconds does not reopen interaction")
	await tap(code)

## Exercise actual final outcomes, including the 35 percent branch rather than its first option.
func case_run(kind: String, code: Key) -> void:
	current_case = kind + "/" + OS.get_keycode_string(code)
	var path: String = "res://scene/events/floor2_event_wish.tscn" if kind == "wish" else "res://scene/chapter4/chapter4_event_%s.tscn" % kind
	if not await enter(path):
		return
	var action: String = "wish:2" if kind == "wish" else "exchange:0" if kind == "exchange" else "opponent:0" if kind == "duel" else "draw"
	await cancel_cases(action,code)
	var key: String = str(controller.get("key"))
	var record: Dictionary = gs.get("chapter4_events")[key]
	var offer: Dictionary = record.get("exchange_offers",[])[0] if kind == "exchange" else {}
	var money: int = int(gs.get("originium_ingots"))
	await confirm(action,code)
	var queued: Array[String] = []
	for item: Dictionary in (gs.get("chapter4_loot") as Dictionary).get(key,{}).get("items",[]):
		if str(item["kind"]) == "collectible" and not bool(item["claimed"]):
			queued.append(str(item["collectible_id"]))
	if kind == "wish":
		check(bool(record.get("resolved",false)) and int(record.get("selected_index",-1)) == 2,"35 percent wish selection actually resolves")
		check((gs.get("collectibles") as Dictionary).is_empty() and queued.size() == (2 if bool(record.get("wish_success",false)) else 0),"wish queues exactly its frozen result in loot")
	elif kind == "exchange":
		var owned: Dictionary = gs.get("collectibles")
		check(bool(record.get("resolved",false)) and not owned.has(str(offer.get("give_id",""))) and queued == [str(offer.get("receive_id",""))],"one old collectible is handed over and the frozen new one waits in loot")
		check(owned.size() == 2,"exchange removes exactly one owned entry before loot claim")
	elif kind == "duel":
		check(bool(controller.call("combat_is_active")) and not bool(room.get("room_cleared")),"opponent confirmation starts the controlled character's duel and locks exits")
	elif kind == "lottery":
		check(int(record.get("draws",0)) == 1,"one confirmed lottery draw only")
		check(int(gs.get("originium_ingots")) < money,"lottery really charges money")
	trace("outcome")

## Run every key and room without freezing process modes, then release audio and room state.
func _run() -> void:
	gs = root.get_node("GameState")
	print("EVENT_LIVE_CONTROLLER_HASH " + str(FileAccess.get_file_as_string("res://scene/chapter4/chapter4_event.gd").hash()))
	for kind: String in ["wish","exchange","duel","lottery"]:
		for code: Key in [KEY_E,KEY_ENTER]:
			await case_run(kind,code)
	controller = null
	current_scene = null
	if room != null:
		room.queue_free()
	await process_frame
	room = null
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.2,true,false,true).timeout
	_write_evidence()
	print("EVENT_LIVE_CONFIRM_RESULT: %d checks, %d failures" % [checks,failures])
	quit(1 if failures > 0 else 0)