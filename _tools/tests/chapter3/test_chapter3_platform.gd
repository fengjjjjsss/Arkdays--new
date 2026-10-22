## ===== 章三 32x32 高台专项：真实节点与真实物理空间，不用替身 =====
##
## 覆盖：默认 24 / 章三显式 32 的尺寸推导、find_exit 外扩环距与跳过阈值、
## 查询必须排除台体自身 RID、交互半径 38 的远近判定、上下台与 8 秒 CD / 疾行绕 CD、
## 空置与被占用两态、24 台面与旧实现逐位恒等、真实 chapter3_sandridge 的 5 座 32 台面。
##
## ⚠️ 本文件**不出现** TacticalPlatform 这个静态类型：命令行 `--script` 入口在本进程
## autoload 注册**之前**就被编译，静态类型会把 tactical_platform.gd → Enemy → Player
## 的依赖链一起提前编译，而 player.gd 里引用了 GameState，于是 player.gd 编译失败并把
## 整条继承链（SquadActor / SkullActor）拖坏（表现为一堆「Nonexistent function」）。
## 因此高台一律按 StaticBody2D 保存、脚本内部成员走 get/call 动态读写，脚本本身也用
## load() 在运行时取（同一坑见 docs/validation.md 的超时复盘）。
##
## 用法：
##   godot --headless --path . --script res://_tools/tests/chapter3/test_chapter3_platform.gd
extends SceneTree

const TRAINING_SCENE: String = "res://scene/skull_squad_test.tscn"
const CHAPTER3_SCENE: String = "res://scene/chapter3/chapter3_sandridge.tscn"
const PICKUP_SPEED: String = "res://resources/pickups/pickup_speed.tres"
const PLATFORM_SCRIPT: String = "res://scene/world/tactical_platform.gd"
const ARENA_ORIGIN: Vector2 = Vector2(4000.0, 4000.0) ## 远离训练场地图的独立实体竞技场。
const SCENE_ARENA_ORIGIN: Vector2 = Vector2(2000.0, 2000.0) ## 真实章三高台的搬运落点。

var _checks: int = 0
var _failures: int = 0
var _room: Node = null
var _skull: Node = null
var _members: Array = []
var _arena: Node2D = null
var _p24: StaticBody2D = null
var _p32: StaticBody2D = null

## 运行时加载高台脚本并实例化，避免静态类型把依赖链提前编译。
func _new_platform() -> StaticBody2D:
	var platform_script: Script = load(PLATFORM_SCRIPT) as Script
	return platform_script.new() as StaticBody2D

## 台面尺寸（脚本自定义导出字段）。
func _size_of(platform: StaticBody2D) -> Vector2:
	return platform.get("platform_size") as Vector2

## 外扩余量（脚本方法）。
func _pad_of(platform: StaticBody2D) -> float:
	return float(platform.call("exit_pad"))

## 下台落点（脚本方法）。
func _exit_of(platform: StaticBody2D, actor: CharacterBody2D) -> Vector2:
	return platform.call("find_exit", actor) as Vector2

## 台面占位（脚本自定义字段，弱引用）。
func _occupant_of(platform: StaticBody2D) -> WeakRef:
	return platform.get("occupant") as WeakRef

## autoload 就绪后载入训练场、搭竞技场并逐项验证。
func _initialize() -> void:
	call_deferred("_run")

## 收集全部失败，保留真实退出码。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("CH3_PLATFORM_FAIL: " + label)

## 运行全部真实高台与物理断言。
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	var packed: PackedScene = load(TRAINING_SCENE) as PackedScene
	_check(packed != null, "三人训练场可载入")
	if packed == null:
		await _finish()
		return
	_room = packed.instantiate()
	root.add_child(_room)
	current_scene = _room
	await process_frame
	await physics_frame
	_members = _room.get("members")
	_check(_members.size() == 3, "训练场实际三名队员")
	for actor: Node in _members:
		if actor.get("role_id") == "skullshatterer":
			_skull = actor
	_check(_skull != null, "第三名队员为碎骨")
	if _skull == null:
		await _finish()
		return
	_freeze()
	_build_arena()
	await physics_frame
	_test_defaults()
	_test_exit_geometry()
	_test_self_exclusion()
	_test_interaction_radius()
	_test_mount_cycle()
	_test_two_states()
	await _test_real_chapter3_platforms()
	await _finish()

## 停止房间、角色与 AI 的自动帧，只按测试显式推进。
func _freeze() -> void:
	_room.set_process(false)
	_room.set_physics_process(false)
	for actor: Node in _members:
		actor.set_physics_process(false)
		actor.set("ai_move_input", Vector2.ZERO)
		actor.set("ai_shoot_input", Vector2.ZERO)
	for ai: Node in _room.get("_ais"):
		ai.set_physics_process(false)

## 独立竞技场：一片空地，只有两座被测高台（默认 24 与章三 32）。
func _build_arena() -> void:
	_arena = Node2D.new()
	_arena.name = "PlatformArena"
	_arena.position = ARENA_ORIGIN
	root.add_child(_arena)
	_p24 = _new_platform()
	_p24.position = Vector2(-120.0, 0.0)
	_arena.add_child(_p24)
	_p32 = _new_platform()
	_p32.set("platform_size", Vector2(32, 32))
	_p32.position = Vector2(120.0, 0.0)
	_arena.add_child(_p32)

## 落点查询：与 find_exit 同口径（r=6 圆、掩码 1|2|4|16）。
func _query_empty(point: Vector2, exclude: Array[RID]) -> bool:
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	var circle: CircleShape2D = CircleShape2D.new()
	circle.radius = 6.0
	query.shape = circle
	query.transform = Transform2D(0.0, point)
	query.collision_mask = 1 | 2 | 4 | 16
	query.exclude = exclude
	return _arena.get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()

## 旧口径副本：环距 [24,32,40]、阈值 20、只排除演员 —— 用于证明 24 台面逐位恒等。
func _legacy_find_exit(platform: StaticBody2D, actor: CharacterBody2D) -> Vector2:
	var points: Array[Vector2] = [platform.get("_entry_point")]
	for distance: float in [24.0, 32.0, 40.0]:
		for index: int in range(8):
			points.append(platform.global_position + Vector2.from_angle(index * PI / 4.0) * distance)
	for point: Vector2 in points:
		if point.distance_to(platform.global_position) < 20.0:
			continue
		var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
		var circle: CircleShape2D = CircleShape2D.new()
		circle.radius = 6.0
		query.shape = circle
		query.transform = Transform2D(0.0, point)
		query.collision_mask = 1 | 2 | 4 | 16
		query.exclude = [actor.get_rid()]
		if platform.get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty():
			return point
	return Vector2(INF, INF)

## 让 find_exit 从第一档环距开始选点（默认首候选是登台点，测试里显式作废）。
func _invalidate_entry(platform: StaticBody2D) -> void:
	platform.set("_entry_point", platform.global_position)

## 碎骨回到地面形态，清空 CD、强化与高台占位。
func _reset_skull() -> void:
	var current: StaticBody2D = _skull.get("platform") as StaticBody2D
	if is_instance_valid(current):
		current.call("release", _skull)
	_skull.set("platform", null)
	_skull.set("is_elevated", false)
	_skull.set("mount_cooldown", 0.0)
	_skull.set("_transition_left", 0.0)
	_skull.set("_grenade_cast_left", 0.0)
	_skull.set("speed_buff_time_left", 0.0)
	_skull.set("is_downed", false)
	_skull.set("is_rescuing", false)
	_skull.set("current_hp", 2.0)
	_skull.set("global_position", ARENA_ORIGIN + Vector2(0.0, 160.0))

## 默认值、外扩余量、自建障碍尺寸都从 platform_size 推导。
func _test_defaults() -> void:
	_check(_size_of(_p24).is_equal_approx(Vector2(24.0, 24.0)), "platform_size 默认值仍是 24x24")
	_check(_size_of(_p32).is_equal_approx(Vector2(32.0, 32.0)), "章三台面显式 32x32")
	_check(is_equal_approx(float(_p32.get("interaction_radius")), 38.0), "交互半径由 32 调到 38")
	for platform: StaticBody2D in [_p24, _p32]:
		var expected: float = maxf(0.0, maxf(_size_of(platform).x, _size_of(platform).y) * 0.5 - 12.0)
		var tag: String = str(int(_size_of(platform).x))
		_check(is_equal_approx(_pad_of(platform), expected), "外扩余量按 platform_size 推导：" + tag)
		_check(platform.collision_layer == 16, "自建障碍仍在第 5 物理层：" + tag)
		_check(platform.is_in_group(&"tactical_platform"), "高台登记在 tactical_platform 组：" + tag)
		var shape: CollisionShape2D = platform.get_child(0) as CollisionShape2D
		var rectangle: RectangleShape2D = shape.shape as RectangleShape2D
		_check(rectangle != null and rectangle.size.is_equal_approx(_size_of(platform)),
				"自建矩形随 platform_size：" + tag)
	_check(is_zero_approx(_pad_of(_p24)), "24 台面外扩余量恒为 0（环距与阈值同旧常量）")
	_check(is_equal_approx(_pad_of(_p32), 4.0), "32 台面外扩余量 4")

## 环距、阈值、自身 RID 排除，以及 24 台面与旧实现的逐位恒等。
func _test_exit_geometry() -> void:
	_invalidate_entry(_p24)
	_invalidate_entry(_p32)
	var new24: Vector2 = _exit_of(_p24, _skull)
	var old24: Vector2 = _legacy_find_exit(_p24, _skull)
	_check(new24.is_finite() and old24.is_finite(), "24 台面两侧实现都能找到落点")
	_check(new24.is_equal_approx(old24), "24 台面落点与旧实现逐位一致：" + str(new24) + "/" + str(old24))
	_check(is_equal_approx(new24.distance_to(_p24.global_position), 24.0), "24 台面第一档环距仍是 24")
	var new32: Vector2 = _exit_of(_p32, _skull)
	var old32: Vector2 = _legacy_find_exit(_p32, _skull)
	_check(new32.is_finite(), "32 台面能找到落点")
	_check(is_equal_approx(new32.distance_to(_p32.global_position), 28.0),
			"32 台面第一档环距 24+pad=28：" + str(new32.distance_to(_p32.global_position)))
	_check(is_equal_approx(old32.distance_to(_p32.global_position), 24.0), "旧常量口径在 32 台面只给 24")
	_check(not new32.is_equal_approx(old32), "32 台面新口径与旧口径落点不同（pad 确实生效）")
	for platform: StaticBody2D in [_p24, _p32]:
		var tag: String = str(int(_size_of(platform).x))
		var pad: float = _pad_of(platform)
		var ring: float = 24.0 + pad
		var minimum: float = maxf(20.0, 20.0 + pad)
		var too_close: int = 0
		var blocked: int = 0
		var self_blocked: int = 0
		for index: int in range(8):
			var point: Vector2 = platform.global_position + Vector2.from_angle(index * PI / 4.0) * ring
			if point.distance_to(platform.global_position) < minimum:
				too_close += 1
			if not _query_empty(point, [_skull.get_rid(), platform.get_rid()]):
				blocked += 1
			if not _query_empty(point, [_skull.get_rid()]):
				self_blocked += 1
		_check(too_close == 0, "第一档环距全部通过跳过阈值：" + tag)
		_check(blocked == 0, "第一档环距不落墙也不落台内：" + tag)
		if pad > 0.0:
			_check(self_blocked > 0, "32 台面不排除自身 RID 时斜向环点会命中台体：" + tag)
		else:
			_check(self_blocked == 0, "24 台面自身不会挡到环点（排除自身为无操作）：" + tag)

## 自身 RID 是否真的必须排除：四个轴向环点用台体层占位块堵死，只剩斜向点可选。
## 斜向第一档环点（28px）恰好压在自建矩形 32x32 的外角上（距边 5.4px < 查询半径 6px）——
## 不排除台体自身 RID 时 8 个点全部落空，落点会掉到第二档 36px，距离断言立刻变红。
func _test_self_exclusion() -> void:
	var platform: StaticBody2D = _new_platform()
	platform.set("platform_size", Vector2(32, 32))
	platform.position = Vector2(0.0, 320.0)
	_arena.add_child(platform)
	for axis: Vector2 in [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP]:
		var blocker: StaticBody2D = StaticBody2D.new()
		blocker.collision_layer = 16
		blocker.collision_mask = 0
		var shape: CollisionShape2D = CollisionShape2D.new()
		var rectangle: RectangleShape2D = RectangleShape2D.new()
		rectangle.size = Vector2(16.0, 16.0)
		shape.shape = rectangle
		blocker.add_child(shape)
		blocker.position = platform.position + axis * 28.0
		_arena.add_child(blocker)
	_invalidate_entry(platform)
	var ring: float = 24.0 + _pad_of(platform)
	var axis_blocked: int = 0
	var diagonal_self_blocked: int = 0
	for index: int in range(8):
		var point: Vector2 = platform.global_position + Vector2.from_angle(index * PI / 4.0) * ring
		if not _query_empty(point, [_skull.get_rid(), platform.get_rid()]):
			axis_blocked += 1
		if index % 2 == 1 and not _query_empty(point, [_skull.get_rid()]):
			diagonal_self_blocked += 1
	_check(axis_blocked == 4, "第一档环距的四个轴向点都被台体层占位块堵住：" + str(axis_blocked))
	_check(diagonal_self_blocked == 4, "四个斜向点若不排除台体自身则全部落空：" + str(diagonal_self_blocked))
	var exit_point: Vector2 = _exit_of(platform, _skull)
	_check(exit_point.is_finite(), "轴向全堵时仍能靠斜向点下台")
	_check(is_equal_approx(exit_point.distance_to(platform.global_position), ring),
			"落点仍在第一档环距 28（斜向点在排除自身后可选）：" + str(exit_point.distance_to(platform.global_position)))

## 交互半径 38：38px 外拒绝登台，38px 内登台且落在 32 台面。
func _test_interaction_radius() -> void:
	_reset_skull()
	_skull.set("global_position", _p32.global_position + Vector2(-44.0, 0.0))
	_check(not bool(_skull.call("request_platform_toggle")), "44px 外不能登台")
	_check(not bool(_skull.get("is_elevated")), "拒绝登台后仍是地面形态")
	_check(_occupant_of(_p32) == null, "拒绝登台不写入占位")
	_skull.set("global_position", _p32.global_position + Vector2(-30.0, 0.0))
	_check(bool(_skull.call("request_platform_toggle")), "30px 内可登台")
	_check(bool(_skull.get("is_elevated")), "登台后进入高台形态")
	_check(_skull.get("platform") == _p32, "登台落在 32 台面而不是训练场 24 台面")
	_check((_skull.get("global_position") as Vector2).is_equal_approx(_p32.global_position), "上台后身体贴台心")

## 8 秒 CD 与疾行绕 CD，下台落点用外扩后的阈值。
func _test_mount_cycle() -> void:
	_check(bool(_skull.get("is_elevated")), "上一步已登台，CD 测试从台上开始")
	_skull.call("_physics_process", 0.3)
	_check(is_equal_approx(float(_skull.get("mount_cooldown")), 8.0), "登台动作完成产生 8 秒 CD")
	_check(not bool(_skull.call("request_platform_toggle")), "8 秒 CD 中拒绝下台")
	_check(bool(_skull.get("is_elevated")), "CD 拒绝后仍在台上")
	_check(bool(_skull.call("apply_pickup", load(PICKUP_SPEED))), "拾取移速道具")
	_check(float(_skull.get("speed_buff_time_left")) > 0.0, "疾行计时已生效")
	_check(bool(_skull.call("request_platform_toggle")), "疾行期间无需等 CD 即可下台")
	_check(not bool(_skull.get("is_elevated")), "成功回到地面")
	_check(_occupant_of(_p32) == null, "下台后占位被释放")
	var landing: Vector2 = _skull.get("global_position")
	_check(landing.distance_to(_p32.global_position) >= 24.0, "下台落点越过 32 台面阈值 24：" + str(landing.distance_to(_p32.global_position)))
	_check(_query_empty(landing, [_skull.get_rid(), _p32.get_rid()]), "下台落点排除演员与台体后实际可站立")
	_skull.call("_physics_process", 0.2)
	_check(is_equal_approx(float(_skull.get("mount_cooldown")), 8.0), "下台动作也产生 8 秒 CD")
	_check(bool(_skull.call("request_platform_toggle")), "疾行期间下台后无需 CD 重新登台")
	_check(bool(_skull.get("is_elevated")), "疾行重新登台成功")

## 空置与被占用两态、非碎骨拒绝、释放可复占。
func _test_two_states() -> void:
	_reset_skull()
	_check(_occupant_of(_p32) == null, "空置台面 occupant 为空")
	_check(not bool(_p32.call("try_mount", _members[0])), "非碎骨角色不能占用高台")
	_skull.set("global_position", _p32.global_position + Vector2(-20.0, 0.0))
	_check(bool(_p32.call("try_mount", _skull)), "空置时碎骨可占用")
	var occupant: WeakRef = _occupant_of(_p32)
	_check(occupant != null and occupant.get_ref() == _skull, "被占用台面 occupant 指向真实碎骨")
	_check(not bool(_p32.call("try_mount", _skull)), "已占用台面拒绝二次登台")
	_p32.call("release", _skull)
	_check(_occupant_of(_p32) == null, "释放后回到空置态")
	_check(bool(_p32.call("try_mount", _skull)), "释放后可再次占用")
	_p32.call("release", _skull)

## 真实 chapter3_sandridge 的 5 座烘焙高台：尺寸、物理层、外扩后的落点。
func _test_real_chapter3_platforms() -> void:
	var packed: PackedScene = load(CHAPTER3_SCENE) as PackedScene
	_check(packed != null, "章三 3-1 场景可载入")
	if packed == null:
		return
	var scene: Node = packed.instantiate()
	var arena: Node2D = Node2D.new()
	arena.name = "Chapter3Arena"
	arena.position = SCENE_ARENA_ORIGIN
	root.add_child(arena)
	var platforms: Array[StaticBody2D] = []
	for child: Node in scene.get_children():
		var child_script: Script = child.get_script() as Script
		if child_script == null or child_script.resource_path != PLATFORM_SCRIPT:
			continue
		var platform: StaticBody2D = child as StaticBody2D
		if platform == null:
			continue
		scene.remove_child(platform)
		platform.owner = null
		arena.add_child(platform)
		platforms.append(platform)
	scene.free()
	await physics_frame
	## 3-1 沙脊哨道按设计表是 3 座（章三八房依次 3/3/4/4/4/5/5/4；末关 2-8 已由用户维护为 6 座）。
	_check(platforms.size() == 3, "3-1 实配 3 座高台：" + str(platforms.size()))
	for platform: StaticBody2D in platforms:
		_check(_size_of(platform).is_equal_approx(Vector2(32.0, 32.0)), "章三高台烘焙为 32x32")
		_check(platform.collision_layer == 16, "章三高台自建障碍在第 5 物理层")
		_check(is_equal_approx(float(platform.get("interaction_radius")), 38.0), "章三高台交互半径 38")
		_invalidate_entry(platform)
		var exit_point: Vector2 = _exit_of(platform, _skull)
		_check(exit_point.is_finite(), "章三高台能找到下台点：" + str(platform.global_position))
		if not exit_point.is_finite():
			continue
		_check(is_equal_approx(exit_point.distance_to(platform.global_position), 28.0),
				"章三高台第一档环距 28：" + str(exit_point.distance_to(platform.global_position)))
		_check(_query_empty(exit_point, [_skull.get_rid(), platform.get_rid()]), "章三高台落点不落墙也不落台内")
	arena.queue_free()
	await process_frame

## 清理节点，输出可信断言数量与退出码。
func _finish() -> void:
	if is_instance_valid(_room):
		_room.queue_free()
	await process_frame
	await create_timer(0.2).timeout
	print("CH3_PLATFORM_%s checks=%d failures=%d" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(0 if _failures == 0 else 1)
