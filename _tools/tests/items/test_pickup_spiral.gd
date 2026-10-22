extends "res://_tools/tests/support/test_harness.gd"
## ===== 真实拾取消耗、重入保护与四向螺旋节拍专项 =====
var notices: int = 0
var room: Node2D
var w: Variant
var kingslayer: Variant
var reentry_pickup: Variant

## 等待autoload完成后启动真实场景。
func _initialize() -> void:
	call_deferred("_run")

## 汇总明确失败原因。
## 从现有角色场景安装SquadActor，禁止AI和真人输入自动开火。
func _member(role: String) -> Variant:
	var actor: Node2D = load("res://scene/player.tscn").instantiate() as Node2D
	actor.set_script(load("res://scene/actors/squad_actor.gd"))
	actor.set("role_id", role)
	actor.position = Vector2(200, 200)
	room.add_child(actor)
	actor.set_physics_process(false)
	actor.set("dev_invincible", true)
	return actor

## 同步拾取通知故意重入第二人接触，验证领取锁在效果执行前已经生效。
func _received(_label: String) -> void:
	notices += 1
	if is_instance_valid(reentry_pickup):
		reentry_pickup.call("_on_body_entered", kingslayer)

## 实例化实际道具Area2D，等待物理信号触发。
func _pickup(config: PickupConfig) -> Variant:
	var item: Variant = load("res://scene/pickup.tscn").instantiate()
	item.config = config
	item.position = w.position
	room.add_child(item)
	return item

## 获取真实弹丸，不依赖伪造计数。
func _bullets() -> Array[Node]:
	var result: Array[Node] = []
	for child: Node in room.get_children():
		if child.get_script() == load("res://scene/combat/bullet.gd"):
			result.append(child)
	return result

## 确认四发互相垂直，方向保留连续15度相位。
func _directions(bullets: Array[Node], offset: int, phase: float) -> void:
	for index: int in range(4):
		if bullets.size() <= offset + index:
			_check(false, "螺旋缺少第%d发" % index)
			continue
		var expected: Vector2 = Vector2.RIGHT.rotated(phase + float(index) * PI / 2.0)
		_check((bullets[offset + index].get("direction") as Vector2).is_equal_approx(expected), "螺旋实际方向%d相位%f" % [index, phase])
		bullets[offset + index].set_physics_process(false)

## 空场、真实敌人、双人同帧和四向旋转都用实际节点执行。
func _run() -> void:
	await process_frame
	root.get_node("GameState").call("reset_run")
	room = Node2D.new()
	root.add_child(room)
	current_scene = room
	w = _member("w")
	kingslayer = _member("kingslayer")
	w.pickup_received.connect(_received)
	kingslayer.pickup_received.connect(_received)
	await physics_frame
	var shock: PickupConfig = load("res://resources/pickups/pickup_shockwave.tres") as PickupConfig
	reentry_pickup = _pickup(shock)
	var empty_item: WeakRef = weakref(reentry_pickup)
	for index: int in range(4):
		await physics_frame
	_check(notices == 1, "空场双人同帧触碰和同步重入只领取一次")
	_check(empty_item.get_ref() == null, "空场冲击波实际移除地面道具")
	_check(get_nodes_in_group(&"shockwave_fx").size() == 1, "空场只产生一次真实冲击波特效")
	w.position = Vector2(280, 200)
	kingslayer.position = w.position
	var enemy: Variant = load("res://resources/enemies/common/enemy_shelled.tscn").instantiate()
	enemy.position = Vector2(310, 200)
	room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.current_hp = 8
	await physics_frame
	reentry_pickup = _pickup(shock)
	var damage_item: WeakRef = weakref(reentry_pickup)
	for index: int in range(4):
		await physics_frame
	_check(notices == 2, "有敌人冲击波仍只结算一名拾取者")
	_check(enemy.current_hp == 5, "真实冲击波仅扣配置3伤害，不被双人触碰重复结算")
	_check(damage_item.get_ref() == null, "伤敌冲击波道具实际释放")
	_check(get_nodes_in_group(&"shockwave_fx").size() == 2, "第二件道具只增加一个实际特效")
	enemy.queue_free()
	w.position = Vector2(400, 400)
	kingslayer.position = Vector2(200, 200)
	w.currunt_shot_pattern = PickupConfig.ShotPattern.SPIRAL
	w.spiral_phase = 0.0
	w.shooting_timer.stop()
	w.call("_try_auto_spiral_shoot")
	var bullets: Array[Node] = _bullets()
	_check(bullets.size() == 4, "首个真实射击节拍生成四发，成功累计不短路")
	_directions(bullets, 0, 0.0)
	_check(is_equal_approx(w.spiral_phase, PI / 12.0), "首节拍后整体相位增加15度")
	_check(w.shooting_timer.time_left > 0.0, "强化螺旋使用实际射击计时器")
	w.call("_try_auto_spiral_shoot")
	_check(_bullets().size() == 4 and is_equal_approx(w.spiral_phase, PI / 12.0), "冷却中既不生成弹丸也不转相位")
	await create_timer(w.shooting_timer.time_left + 0.03).timeout
	w.call("_try_auto_spiral_shoot")
	bullets = _bullets()
	_check(bullets.size() == 8, "冷却结束第二节拍再生成四发")
	_directions(bullets, 4, PI / 12.0)
	_check(is_equal_approx(w.spiral_phase, PI / 6.0), "第二节拍相位累计30度")
	## W 大招射速 −25%（用户要求）：形态倍率不变，螺旋弹幕的有效射速与间隔各差 0.75 / 1.333 倍。
	var spiral_item: PickupConfig = load("res://resources/pickups/pickup_spiral.tres") as PickupConfig
	w.call("apply_pickup", spiral_item)
	await physics_frame
	w.currunt_shot_pattern = PickupConfig.ShotPattern.NORMAL
	var plain_rate: float = float(w.call("_get_effective_fire_rate_mutiplier"))
	var plain_interval: float = float(w.call("_get_effective_fire_interval"))
	w.currunt_shot_pattern = PickupConfig.ShotPattern.SPIRAL
	var spiral_rate: float = float(w.call("_get_effective_fire_rate_mutiplier"))
	var spiral_interval: float = float(w.call("_get_effective_fire_interval"))
	_check(is_equal_approx(spiral_rate, plain_rate * 0.75), "W 大招射速减25%%（%.2f -> %.2f）" % [plain_rate, spiral_rate])
	_check(is_equal_approx(spiral_interval, plain_interval / 0.75), "W 大招射击间隔加33%%（%.3f -> %.3f 秒）" % [plain_interval, spiral_interval])
	w.currunt_shot_pattern = PickupConfig.ShotPattern.NORMAL
	w.call("_spawn_bullet", Vector2.RIGHT.rotated(deg_to_rad(25.0)))
	bullets = _bullets()
	_check(bullets.size() == 9 and (bullets[8].get("direction") as Vector2).is_equal_approx(Vector2(1, 1).normalized()), "普通射击仍吸附45度八向")
	await _test_box_spiral_pickup(spiral_item)
	for audio_child: Node in root.get_node("AudioManager").get_children():
		if audio_child is AudioStreamPlayer:
			(audio_child as AudioStreamPlayer).stop()
			(audio_child as AudioStreamPlayer).stream = null
	room.queue_free()
	await create_timer(0.2).timeout
	await process_frame
	print("PICKUP_SPIRAL_%s: checks=%d failures=%d" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	call_deferred("quit", 0 if failures == 0 else 1)

## 惊喜IV自己的盒子仍限制普通攻击，但不能吞掉已领取的状态强化弹幕。
func _test_box_spiral_pickup(config: PickupConfig) -> void:
	var gs: Node = root.get_node("GameState")
	for level: int in range(1, 5):
		_check(bool(gs.call("grant_effect", "w_surprise_%d" % level)), "授予惊喜%d" % level)
	var box: Node2D = load("res://scene/effects/w_time_bomb.gd").new() as Node2D
	box.set("source", w)
	box.set("fuse", 30.0)
	box.position = w.position + Vector2(64, 0)
	room.add_child(box)
	box.set_physics_process(false)
	w.currunt_shot_pattern = PickupConfig.ShotPattern.NORMAL
	w.shooting_timer.stop()
	var before: int = _bullets().size()
	w.call("_try_shoot", Vector2.RIGHT)
	_check(_bullets().size() == before, "惊喜IV自己的盒子在场仍限制普通枪击")
	reentry_pickup = _pickup(config)
	var item_ref: WeakRef = weakref(reentry_pickup)
	for index: int in range(4):
		await physics_frame
	_check(item_ref.get_ref() == null, "盒子在场时真实强化道具成功领取")
	_check(w.form_buff_time_left > 0.0 and w.currunt_shot_pattern == PickupConfig.ShotPattern.SPIRAL, "领取后强化形态及计时实际生效")
	w.shooting_timer.stop()
	w.call("_try_auto_spiral_shoot")
	var spawned: Array[Node] = _bullets()
	_check(spawned.size() == before + 4, "盒子在场时状态强化仍实际生成四发螺旋弹丸")
	if spawned.size() == before + 4:
		_directions(spawned, before, 0.0)
	w.call("_update_pickup_effects", config.duration + 0.01)
	_check(w.currunt_shot_pattern == PickupConfig.ShotPattern.NORMAL, "强化到期正常恢复普通射击")
	w.shooting_timer.stop()
	before = _bullets().size()
	w.call("_try_shoot", Vector2.RIGHT)
	_check(_bullets().size() == before, "强化到期后惊喜IV普通枪击限制恢复")
	box.queue_free()
	await process_frame
	w.call("_try_shoot", Vector2.RIGHT)
	_check(_bullets().size() == before + 1, "盒子离场后普通攻击恢复")
