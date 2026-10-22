## ===== 碎骨强化(大招)实机输出实测：台下自动追踪三榴弹 vs 台上五枚天降 =====
## 运行: godot --headless --path . --script res://_tools/diagnostics/probe_skull_dps.gd
## 固定靶、真实物理帧、真实发射物与真实伤害结算；只说明武器输出样本，不代表整章平衡。
extends SceneTree

const FRAMES: int = 350 ## 5.83秒，短于状态强化6秒窗口，靠手动续时覆盖整段。
const SETTLE_FRAMES: int = 90 ## 换配置前让上一段飞行的榴弹全部落地结算。
const TARGET_HP: float = 1000000.0 ## 靶子不会死，避免中途换目标。
const GROUND_POS: Vector2 = Vector2(96, 104)
const GROUND_TARGET: Vector2 = Vector2(136, 104)

var _room: Node = null
var _skull: Node = null
var _enemy: Node2D = null
var _grenades: int = 0
var _sky_grenades: int = 0
var _bullets: int = 0
var _frames: int = FRAMES
var _settle: int = SETTLE_FRAMES
var _skull_home: Vector2 = GROUND_POS ## 每帧回钉的位置：固定靶夹具要的是稳定几何，不是走位。
var _enemy_home: Vector2 = GROUND_TARGET
var _shoot_dir: Vector2 = Vector2.RIGHT

## 等待 autoload 就绪后进入实测（缺这一层，--script 模式不会自己起帧）。
func _initialize() -> void:
	call_deferred("_run")

## 可选：`-- <实测帧数> <沉降帧数>` 覆盖默认，便于先跑小样本冒烟。
func _apply_cli_overrides() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() >= 1:
		_frames = maxi(1, args[0].to_int())
	if args.size() >= 2:
		_settle = maxi(0, args[1].to_int())
	printerr("DPS frames=%d settle=%d" % [_frames, _settle])

## 记录真实生成的发射物，证明机制确实在跑而不是只算了公式。
func _observe(node: Node) -> void:
	if node.get_script() == load("res://scene/effects/skull_grenade.gd"):
		_grenades += 1
		if bool(node.get("from_sky")):
			_sky_grenades += 1
	elif node.get_script() == load("res://scene/combat/bullet.gd"):
		_bullets += 1

## 查询训练场高台节点而不依赖命名。
func _find_platform() -> Node:
	for node: Node in _room.find_children("*", "StaticBody2D", true, false):
		if node.has_method("try_mount"):
			return node
	return null

## 单段实测：先清干净再续满强化，返回伤害与发射物计数。
func _measure(defense: int, elevated: bool) -> Dictionary:
	printerr("MEASURE start def=%d elevated=%s" % [defense, str(elevated)])
	_skull.set("form_buff_time_left", 0.0)
	(_enemy.get("config") as Resource).set("defense", defense)
	for index: int in range(_settle):
		await physics_frame
	printerr("MEASURE settled")
	_enemy.set("current_hp", TARGET_HP)
	await physics_frame
	var hp_before: float = float(_enemy.get("current_hp"))
	var grenades_before: int = _grenades
	var sky_before: int = _sky_grenades
	var bullets_before: int = _bullets
	_skull.call("apply_pickup", load("res://resources/pickups/pickup_spiral.tres"))
	_skull.set("form_buff_time_left", 9999.0)
	for index: int in range(_frames):
		_skull.set("global_position", _skull_home)
		_enemy.global_position = _enemy_home
		_skull.set("ai_move_input", Vector2.ZERO)
		_skull.set("ai_shoot_input", _shoot_dir)
		if elevated:
			_skull.set("form_buff_time_left", 9999.0)
			_skull.set("grenade_aim", _enemy_home)
		await physics_frame
	var damage: float = hp_before - float(_enemy.get("current_hp"))
	printerr("MEASURE diag def=%d elevated=%s enemy_valid=%s enemy_pos=%s hp=%.1f dead=%s skull_pos=%s in_group=%s group_size=%d" % [
		defense, str(elevated), str(is_instance_valid(_enemy)), str(_enemy.global_position),
		float(_enemy.get("current_hp")), str(_enemy.get("is_dead")), str((_skull as Node2D).global_position),
		str(_enemy.is_in_group(&"enemy")), get_nodes_in_group(&"enemy").size(),
	])
	var live: Array[String] = []
	for node: Node in get_nodes_in_group(&"skull_grenade"):
		live.append(str((node as Node2D).global_position))
	printerr("MEASURE live_grenades=%d %s" % [live.size(), ", ".join(live)])
	printerr("MEASURE done def=%d elevated=%s damage=%.1f" % [defense, str(elevated), damage])
	var row: Dictionary = {
		"defense": defense,
		"elevated": elevated,
		"damage": damage,
		"dps": damage * 60.0 / float(_frames),
		"grenades": _grenades - grenades_before,
		"sky": _sky_grenades - sky_before,
		"bullets": _bullets - bullets_before,
	}
	print("SKULL_DPS_PHASE %s defense=%d damage=%.1f dps=%.2f grenades=%d sky=%d bullets=%d" % [
		"platform" if elevated else "ground", defense, damage, row["dps"],
		row["grenades"], row["sky"], row["bullets"],
	])
	return row

## 真实训练场里跑四段：台下/台上 × 防御0/防御2。
func _run() -> void:
	_apply_cli_overrides()
	root.get_node("GameState").call("reset_run")
	printerr("DPS gamestate ready")
	_room = (load("res://scene/skull_squad_test.tscn") as PackedScene).instantiate()
	root.add_child(_room)
	current_scene = _room
	await process_frame
	await physics_frame
	_room.set_process(false)
	_room.set_physics_process(false)
	for member: Node in _room.get("members"):
		if member.get("role_id") == "skullshatterer":
			_skull = member
		else:
			member.set_physics_process(false)
	for ai: Node in _room.get("_ais"):
		ai.set_physics_process(false)
	_enemy = (load("res://resources/enemies/common/enemy_basic.tscn") as PackedScene).instantiate() as Node2D
	var config: Resource = (_enemy.get("config") as Resource).duplicate()
	config.set("max_hp", TARGET_HP)
	config.set("pickup_drop_chance", 0.0)
	config.set("defense", 0)
	_enemy.set("config", config)
	_room.add_child(_enemy)
	_enemy.set_physics_process(false)
	(_enemy.get_node("ToachDamageArea") as Area2D).set_deferred("monitoring", false)
	node_added.connect(_observe)
	await physics_frame
	printerr("DPS setup ready")
	_skull.set("is_controlled", false)
	_skull_home = GROUND_POS
	_enemy_home = GROUND_TARGET
	_shoot_dir = Vector2.RIGHT
	_skull.set("global_position", _skull_home)
	_enemy.global_position = _enemy_home
	await physics_frame

	var ground0: Dictionary = await _measure(0, false)
	var ground2: Dictionary = await _measure(2, false)

	var platform: Node = _find_platform()
	var mounted: bool = false
	if platform != null:
		_skull.set("global_position", (platform as Node2D).global_position + Vector2(0, 24))
		await physics_frame
		await physics_frame
		if bool(_skull.call("request_platform_toggle")):
			for index: int in range(40):
				await physics_frame
			mounted = bool(_skull.get("is_elevated"))
	var platform_target: Vector2 = GROUND_TARGET
	if mounted:
		_skull_home = (platform as Node2D).global_position
		var distances: Array[float] = [72.0, 56.0, 96.0, 44.0, 120.0]
		for step: int in range(16):
			var angle: float = 0.0 if step == 0 else deg_to_rad(float(step) * 22.5)
			for dist: float in distances:
				var candidate: Vector2 = _skull_home + Vector2(dist, 0).rotated(angle)
				if bool(_skull.call("_valid_grenade_floor", candidate)):
					platform_target = candidate
					break
			if platform_target != GROUND_TARGET:
				break
		_enemy_home = platform_target
		_shoot_dir = _skull_home.direction_to(_enemy_home)
		_enemy.global_position = platform_target
		await physics_frame
	print("SKULL_DPS_SETUP platform=%s skull_home=%s target=%s shoot=%s" % [
		str(mounted), str(_skull_home), str(platform_target), str(_shoot_dir),
	])

	var platform0: Dictionary = {"damage": 0.0, "dps": 0.0, "grenades": 0, "sky": 0, "bullets": 0}
	var platform2: Dictionary = platform0
	if mounted:
		platform0 = await _measure(0, true)
		platform2 = await _measure(2, true)

	print("SKULL_DPS ground_def0=%.2f ground_def2=%.2f platform_def0=%.2f platform_def2=%.2f dps target_hp=%.0f" % [
		ground0["dps"], ground2["dps"], platform0["dps"], platform2["dps"], TARGET_HP,
	])
	_room.queue_free()
	await process_frame
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		channel.call("stop")
		channel.set("stream", null)
	await create_timer(0.2).timeout
	OS.delay_msec(250)
	await process_frame
	quit(0 if mounted else 1)
