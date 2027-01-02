## ===== Actual pickup feedback and chapter-one camera regression =====
extends SceneTree

var _checks: int = 0
var _failures: int = 0
var _messages: Array[String] = []

## Defer until autoload initialization finishes.
func _initialize() -> void:
	_run.call_deferred()

## Report all failures and preserve a nonzero exit code.
func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("PICKUP_CAMERA_FAIL: " + label)

## Capture the actual actor signal independently from the UI.
func _capture(message: String) -> void:
	_messages.append(message)

## Exercise every production drop through real actors, including companion collection.
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	var audio: Node = root.get_node("AudioManager")
	var original_pool: Array[AudioStreamPlayer] = audio.get("_sfx_pool")
	var quiet_pool: Array[AudioStreamPlayer] = []
	audio.set("_sfx_pool", quiet_pool)
	var room: Node2D = (load("res://scene/skull_squad_test.tscn") as PackedScene).instantiate() as Node2D
	root.add_child(room)
	current_scene = room
	await process_frame
	await physics_frame
	room.set_process(false)
	room.set_physics_process(false)
	var members: Array = room.get("members")
	for ai: Node in room.get("_ais"):
		ai.set_physics_process(false)
	for actor: Variant in members:
		actor.set_physics_process(false)
		actor.pickup_received.connect(_capture)
		_check((actor.collision_mask & 16) != 0, "ground actor blocks platforms")
	var ui: Node = load("res://scene/ui/ui.gd").new() as Node
	ui.name = "UI"
	room.add_child(ui)
	ui.set_process(false)
	var w: Variant = members[0]
	var king: Variant = members[1]
	var skull: Variant = members[2]
	w.global_position = Vector2(96, 104)
	king.global_position = Vector2(120, 104)
	skull.global_position = Vector2(150, 104)
	var names: Array[String] = ["speed", "rapid", "spiral", "shield", "medkit", "pierce", "shockwave", "slowfield", "ally_shield", "ally_heal", "silence_field"]
	for item: String in names:
		w.shield_cells = 0
		king.shield_cells = 0
		skull.shield_cells = 0
		king.current_hp = 0.5
		var config: PickupConfig = load("res://resources/pickups/pickup_%s.tres" % item) as PickupConfig
		var before: int = _messages.size()
		_check(w.apply_pickup(config), "W applies " + item)
		_check(_messages.size() == before + 1, "one signal per successful " + item)
		var message: String = _messages.back()
		_check(message.begins_with("W：") and message.length() > config.display_name.length() + 8, "actual effect " + item)
		if item == "ally_heal":
			_check(message.contains("弑君者恢复1.0生命"), "heal identifies actual nearest target")
	var rapid: PickupConfig = load("res://resources/pickups/pickup_rapid.tres") as PickupConfig
	var spiral: PickupConfig = load("res://resources/pickups/pickup_spiral.tres") as PickupConfig
	var pierce: PickupConfig = load("res://resources/pickups/pickup_pierce.tres") as PickupConfig
	_check(king.apply_pickup(rapid) and float(king.get("attack_override_left")) > 0.0 and _messages.back().contains("360°刀圈（%.1f秒）" % float(king.get("attack_override_left"))), "companion knife circle feedback")
	_check(king.apply_pickup(pierce) and float(king.get("attack_override_left")) > 0.0 and _messages.back().contains("强化突刺，伤害+1（%.1f秒）" % float(king.get("attack_override_left"))), "companion thrust feedback")
	var king_timers: Node = ui.get_node("HUD/PickupTimers_" + str(king.get_instance_id()))
	var textures: Dictionary = king_timers.get("textures")
	_check(textures.size() == 1 and textures.get(&"attack_override_left") == pierce.icon_texture, "new attack replaces previous timed icon")
	_check(king.apply_pickup(spiral) and _messages.back().contains("黑雾冲刺＋360°刀圈（6.0秒）"), "companion sprint feedback")
	_check(skull.apply_pickup(spiral) and _messages.back().contains("三连榴弹／台上自动五枚炮击（6.0秒）"), "skull grenade feedback")
	_check(textures.size() == 1 and textures.get(&"sprint_time_left") == spiral.icon_texture, "sprint replaces thrust")
	var w_timers: Control = ui.get_node("HUD/PickupTimers_" + str(w.get_instance_id())) as Control
	var active: Dictionary = w_timers.get("textures")
	_check(active.size() == 5 and active.has(&"_regen_time_left"), "only timed pickups remain visible")
	w.speed_buff_time_left = 0.0
	w_timers.call("_process", 0.0)
	_check(active.size() == 4 and not active.has(&"speed_buff_time_left"), "expiry follows actor clock")
	for clock: StringName in active.keys():
		w.set(clock, 0.0)
	w_timers.call("_process", 0.0)
	_check(not w_timers.visible and not w_timers.is_processing(), "empty timer strip retires")
	var notice: Label = ui.get("_notice") as Label
	var queue: Array[String] = ui.get("_notice_queue")
	var icons: Array = ui.get("_pickup_icons")
	_check(notice.text.is_empty() and queue.is_empty(), "pickup effects do not enqueue text")
	_check(icons.size() == 6 and icons.back().texture == spiral.icon_texture, "burst keeps latest six item icons")
	ui.call("show_pickup_notice", _messages.back())
	_check(notice.text.is_empty() and queue.is_empty(), "same-frame duplicate relay ignored")
	ui.call("show_pickup_notice", "整备完成")
	ui.call("show_pickup_notice", "萨卡兹们立起了战旗")
	_check(notice.text == "整备完成" and queue.size() == 1, "story messages retain their own channel")
	ui.call("_process", 3.1)
	_check(notice.text == "萨卡兹们立起了战旗" and queue.is_empty(), "broadcast advances")
	_check(ui.get_node_or_null("HUD/RunStats") == null, "growth meters removed")
	var platform: Node2D = get_first_node_in_group(&"tactical_platform") as Node2D
	skull.global_position = platform.global_position + Vector2(0, 24)
	_check(skull.request_platform_toggle() and (skull.collision_mask & 16) == 0, "mounted occupant clears tile platform mask")
	skull.call("force_down")
	_check((skull.collision_mask & 16) != 0, "downed occupant restores platform mask")
	var support: PickupConfig = load("res://resources/pickups/pickup_ally_shield.tres") as PickupConfig
	king.shield_cells = 3
	skull.current_hp = 0.0
	var drop: Variant = (load("res://scene/pickup.tscn") as PackedScene).instantiate()
	drop.config = support
	room.add_child(drop)
	drop.global_position = w.global_position
	var before_block: int = _messages.size()
	drop.call("_on_body_entered", w)
	_check(not drop.is_queued_for_deletion() and bool(drop.get("_support_blocked")), "ineffective support stays and blinks")
	_check(_messages.size() == before_block, "ineffective pickup emits no success")
	king.shield_cells = 0
	drop.call("_on_body_entered", w)
	_check(drop.is_queued_for_deletion() and _messages.size() == before_block + 1, "blocked support becomes collectible")
	drop.call("_on_body_entered", king)
	_check(_messages.size() == before_block + 1, "shared pickup claim prevents repeat consumption")
	await create_timer(0.8).timeout
	_check(icons.is_empty(), "icon flights finish without waiting on text")
	for index: int in range(5):
		var map: Node2D = (load("res://scene/floor1/floor1_%d.tscn" % index) as PackedScene).instantiate() as Node2D
		var ground: TileMapLayer = map.get_node("GroundTileMapLayer") as TileMapLayer
		var bounds: Rect2i = ground.get_used_rect()
		var camera: Camera2D = map.get_node("Player/Camera2D") as Camera2D
		print("MAP_CAMERA map%d bounds=%s zoom=%s" % [index, bounds, camera.zoom])
		_check(camera.zoom == Vector2(2.25, 2.25), "chapter-one zoom " + str(index))
		_check(camera.limit_left == bounds.position.x * 16 and camera.limit_top == bounds.position.y * 16 and camera.limit_right == bounds.end.x * 16 and camera.limit_bottom == bounds.end.y * 16, "chapter-one camera bounds " + str(index))
		map.free()
	if is_instance_valid(room):
		room.queue_free()
		await process_frame
	audio.set("_sfx_pool", original_pool)
	for channel: Node in audio.get_children():
		if channel is AudioStreamPlayer:
			(channel as AudioStreamPlayer).stop()
			(channel as AudioStreamPlayer).stream = null
	await create_timer(0.1).timeout
	print("PICKUP_CAMERA_RESULT checks=%d failures=%d" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
