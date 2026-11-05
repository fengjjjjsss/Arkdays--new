## ===== 贴脸射击与猎狗间距：真实物理空间回归 =====
extends SceneTree

var _world: Node2D
var _player: Node2D
var _checks: int = 0
var _failures: int = 0

## 等待autoload后加载真实项目资源。
func _initialize() -> void:
	call_deferred("_run")

## 在真实碰撞空间验证八方向枪口盲区、墙阻挡与猎狗追击间距。
func _run() -> void:
	_world = Node2D.new()
	root.add_child(_world)
	current_scene = _world
	var poly: NavigationPolygon = NavigationPolygon.new()
	poly.vertices = PackedVector2Array([Vector2.ZERO, Vector2(500,0), Vector2(500,500), Vector2(0,500)])
	poly.add_polygon(PackedInt32Array([0,1,2,3]))
	var region: NavigationRegion2D = NavigationRegion2D.new()
	region.navigation_polygon = poly
	_world.add_child(region)
	_player = (load("res://scene/player.tscn") as PackedScene).instantiate() as Node2D
	_world.add_child(_player)
	_player.set_physics_process(false)
	_player.set("dev_invincible", true)
	_player.global_position = Vector2(200,200)
	await physics_frame
	await physics_frame
	for index: int in range(8):
		var direction: Vector2 = Vector2.RIGHT.rotated(float(index) * PI / 4.0)
		var hound: Node2D = _spawn_hound(_player.global_position + direction * 8.0)
		await physics_frame
		await physics_frame
		_player.call("_spawn_bullet", direction)
		_expect(int(hound.get("current_hp")) == 1, "八方向%d：玩家与枪口间猎狗立即命中" % index)
		await physics_frame
		await physics_frame
		_expect(int(hound.get("current_hp")) == 1, "八方向%d：同一发射线/区域不重复扣血" % index)
		_player.call("_spawn_bullet", direction)
		_expect(bool(hound.get("is_dead")), "八方向%d：贴脸猎狗可正常击杀" % index)
		hound.queue_free()
		await process_frame
	var probe: Area2D = (load("res://scene/bullet.tscn") as PackedScene).instantiate() as Area2D
	_expect(probe.collision_mask == 8, "玩家子弹主动监听Enemy受击区域，双方信号共享单次伤害")
	probe.free()
	await _test_wall()
	await _test_flight_and_overlap()
	await _test_hound_spacing()
	_world.queue_free()
	await process_frame
	print("CLOSE_COMBAT_%s: %d checks, %d failures" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(0 if _failures == 0 else 1)

## 实例化配置不变的猎狗，单独关闭AI方便测量命中；固定2点现血，命中断言不随猎狗数值调整。
func _spawn_hound(position: Vector2) -> Node2D:
	var hound: Node2D = (load("res://resources/enemies/reunion/enemy_reunion_hound.tscn") as PackedScene).instantiate() as Node2D
	_world.add_child(hound)
	hound.global_position = position
	hound.set_physics_process(false)
	hound.set("current_hp", 2)
	return hound

## 枪口补段遇墙优先停止，不能隔墙伤敌。
func _test_wall() -> void:
	var wall: StaticBody2D = StaticBody2D.new()
	wall.collision_layer = 1
	var collision: CollisionShape2D = CollisionShape2D.new()
	var shape: RectangleShape2D = RectangleShape2D.new()
	shape.size = Vector2(2,40)
	collision.shape = shape
	wall.add_child(collision)
	_world.add_child(wall)
	wall.global_position = _player.global_position + Vector2(6,0)
	var hound: Node2D = _spawn_hound(_player.global_position + Vector2(16,0))
	await physics_frame
	await physics_frame
	_player.call("_spawn_bullet", Vector2.RIGHT)
	await physics_frame
	await physics_frame
	_expect(int(hound.get("current_hp")) == 2, "枪口前薄墙阻挡补段，墙后猎狗不掉血")
	wall.queue_free()
	hound.queue_free()
	await process_frame

## 连续飞行与同点重叠也能命中，射线和区域共用一次结算。
func _test_flight_and_overlap() -> void:
	var hound: Node2D = _spawn_hound(_player.global_position + Vector2(40,0))
	await physics_frame
	await physics_frame
	_player.call("_spawn_bullet", Vector2.RIGHT)
	for frame: int in range(8):
		await physics_frame
	_expect(int(hound.get("current_hp")) == 1, "飞行段跨帧命中后只扣一次血")
	hound.queue_free()
	await process_frame
	hound = _spawn_hound(_player.global_position + Vector2(28, 7.5))
	await physics_frame
	await physics_frame
	_player.call("_spawn_bullet", Vector2.RIGHT)
	for frame: int in range(8):
		await physics_frame
	_expect(int(hound.get("current_hp")) == 1, "射线外2px子弹半径擦碰由Area结算且不重复扣血")
	hound.queue_free()
	await process_frame
	hound = _spawn_hound(_player.global_position)
	await physics_frame
	await physics_frame
	_player.call("_spawn_bullet", Vector2.LEFT)
	_expect(int(hound.get("current_hp")) == 1, "与玩家中心完全重叠的猎狗也能命中")
	hound.queue_free()
	await process_frame

## 高速猎狗仍追击，但停在咬击范围并能解除意外重叠。
func _test_hound_spacing() -> void:
	var hound: Node2D = _spawn_hound(_player.global_position + Vector2(8,0))
	hound.set_physics_process(true)
	for frame: int in range(30):
		await physics_frame
	_expect(hound.global_position.distance_to(_bite_center()) >= 11.5, "猎狗贴脸后退回12px咬击间距")
	_expect(is_equal_approx(float(hound.call("_get_speed")), 72.0), "猎狗二次削速后为72（低于玩家96）")
	_player.global_position += Vector2(-40,0)
	for frame: int in range(90):
		await physics_frame
	var gap: float = hound.global_position.distance_to(_bite_center())
	_expect(gap >= 11.5 and gap <= 13.0, "猎狗高速追上静止玩家后不会穿过玩家碰撞体")
	hound.queue_free()
	await process_frame
	_player.set("dev_invincible", false)
	for direction: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		_player.set("is_invincible", false)
		_player.set("invincible_time_left", 0.0)
		_player.set("shield_cells", 0)
		_player.set("current_hp", 3)
		hound = _spawn_hound(_bite_center() + direction * 28.0)
		hound.set_physics_process(true)
		for frame: int in range(35):
			await physics_frame
		_expect(float(_player.get("current_hp")) < 3.0, "保留12px间距时猎狗从%s方向也能实际咬到玩家（现血%s）" % [str(direction), str(_player.get("current_hp"))])
		if direction != Vector2.DOWN:
			hound.queue_free()
			await process_frame
	var first_bite: float = float(_player.get("current_hp"))
	## 本场玩家物理冻结，受击无敌不会自己走完，手动清掉才测得到第二口。
	_player.set("is_invincible", false)
	_player.set("invincible_time_left", 0.0)
	for frame: int in range(90):
		await physics_frame
	_expect(float(_player.get("current_hp")) < first_bite, "玩家站着不动时猎狗按间隔继续咬击（现血%s）" % str(_player.get("current_hp")))
	var body: CollisionShape2D = hound.get_node("CollisionShape2D") as CollisionShape2D
	_expect(is_equal_approx((body.shape as CircleShape2D).radius, 4.0), "咬击区域外扩不改变猎狗窄路身体半径")
	hound.queue_free()
	await process_frame

## 猎狗站距以玩家碰撞体为准。
func _bite_center() -> Vector2:
	return (_player.get_node("CollisionShape2D") as Node2D).global_position

## 记录所有检查而不使异步测试挂起。
func _expect(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("PASS: ", label)
	else:
		_failures += 1
		push_error("FAIL: " + label)
