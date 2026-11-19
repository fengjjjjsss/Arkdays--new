## ===== 揭瓦 AI：台上"有目标"必须等于"能输出"（W01）与投盒半径（W02）=====
## 运行: godot --headless --path . --script res://_tools/tests/actors/test_w_rooftop_ai.gd
##
## 夹具用 `skull_squad_test.tscn`：它由 squad_test.gd 装两座真实 TacticalPlatform（(96,80)/(192,136)），
## 队员是真实 player.tscn + squad_actor.gd，AI 是真实 squad_ai.gd，物理帧真实推进；
## 只把人控关掉、把另外两名队员的物理与 AI 停掉，避免与揭瓦无关的分支抢走决策。
## 对应审计事实：
##   W01 揭瓦I+惊喜I：台上准心锁定单个地面敌 12.1 秒，枪线判否、储能已满、CD 为 0，却仍不下台。
##   W02 惊喜I：真实半径 57.6，三名 72~76px 外的敌人仍被当成"值得投盒"，三格盒子空耗。
extends SceneTree

## 注意：--script 的 SceneTree 测试在 autoload 就绪前就被编译，因此这里不能使用项目里的
## class_name 类型标注（Enemy / SquadActor 的脚本依赖 GameState，编译期会解析失败）；
## 统一用 Node2D + set()/call()，与本仓库其它 --script 测试一致。
var _checks: int = 0
var _failures: int = 0
var _room: Node = null
var _w: Node2D = null
var _ai: Node = null
var _gs: Node = null

## 等 autoload 就绪后建立真实训练场。
func _initialize() -> void:
	call_deferred("_run")

## 逐项计数，失败打印原因。
func _check(ok: bool, message: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("W_ROOFTOP_FAIL: " + message)

## 真实敌人：只停自主移动与接触伤害，保留受击躯干（准心与枪线都读真实位置）。
func _enemy(point: Vector2, hp: float) -> Node2D:
	var enemy: Node2D = (load("res://resources/enemies/common/enemy_basic.tscn") as PackedScene).instantiate() as Node2D
	var config: Resource = (enemy.get("config") as Resource).duplicate()
	config.set("pickup_drop_chance", 0.0)
	enemy.set("config", config)
	_room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = point
	enemy.set("current_hp", hp)
	enemy.set("max_hp", int(hp))
	return enemy

## 清掉场上敌人，等一帧让释放生效。
func _clear_enemies() -> void:
	for node: Node in get_nodes_in_group(&"enemy"):
		node.queue_free()
	await process_frame
	await physics_frame

## 强制登台并跳过上下台冷却（审计现场台上的 CD 已经是 0：登台 8 秒后才复现 W01）。
func _force_mount() -> void:
	_w.global_position = Vector2(96.0, 104.0)
	_w.set("_transition_left", 0.0)
	_w.set("mount_cooldown", 0.0)
	_check(bool(_w.call("request_w_platform_toggle")) and bool(_w.get("is_elevated")), "真实入口登台成功")
	_w.set("_transition_left", 0.0)
	_w.set("mount_cooldown", 0.0)

## 推进真实物理帧，并在每帧按正常帧序手动跑一次 W 的托管决策（AI 优先级 -10，先于角色执行）。
func _run_frames(count: int) -> int:
	var elevated_frames: int = 0
	for index: int in range(count):
		_ai.call("_physics_process", 1.0 / 60.0)
		await physics_frame
		if bool(_w.get("is_elevated")):
			elevated_frames += 1
	return elevated_frames

func _run() -> void:
	_gs = root.get_node("GameState")
	_gs.call("reset_run")
	_room = (load("res://scene/skull_squad_test.tscn") as PackedScene).instantiate()
	root.add_child(_room)
	current_scene = _room
	await process_frame
	await physics_frame
	_room.set_physics_process(false)
	var members: Array = _room.get("members")
	for member: Node in members:
		member.set("is_controlled", false)
		if member.get("role_id") != "w":
			member.set_physics_process(false)
	for ai: Node in _room.get("_ais"):
		ai.set_physics_process(false)
		if ai.get_script() != load("res://scene/squad/squad_ai.gd"):
			ai.set("enabled", false)
	_w = members[0] as Node2D
	_ai = _room.get("_ais")[0]
	## 盒子储能清零：本夹具只判"柜里的盒子值不值得放"，不让真实盒子落地改变收益计算。
	_w.set("bomb_cells", 0)
	_check(_gs.call("grant_effect", "w_rooftop_1"), "授予揭瓦I（才能上下台）")
	_check(_gs.call("grant_effect", "w_surprise_1"), "授予惊喜I（真实半径 96×0.6=57.6）")
	_ai.call("_ensure_target")
	_ai.get("_support").set("target_body", _w)
	_ai.get("_support").call("_prepare", 0.0)
	await physics_frame

	await _test_box_radius()
	await _test_rooftop_blind_leave()
	await _test_rooftop_keeps_output()

	_room.queue_free()
	await process_frame
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		(channel as AudioStreamPlayer).stop()
		(channel as AudioStreamPlayer).stream = null
	await create_timer(0.2).timeout
	print("W_ROOFTOP_%s checks=%d failures=%d" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(0 if _failures == 0 else 1)

## W02：投盒收益按真实生效半径计数，门槛随半径归一化（半径越小要求越少）。
func _test_box_radius() -> void:
	await _clear_enemies()
	_w.global_position = Vector2(96.0, 104.0)
	_ai.get("_support").call("_prepare", 0.0)
	_check(is_equal_approx(float(_w.call("time_bomb_radius")), 57.6), "惊喜I 的真实爆炸半径 = 57.6（96×0.6）")
	_check(int(_ai.call("_bomb_target_count", 57.6, false)) == 3, "半径=基准线时地面门槛仍是 3 人")
	_check(int(_ai.call("_bomb_target_count", 57.6, true)) == 2, "半径=基准线时台上门槛仍是 2 人")
	_check(int(_ai.call("_bomb_target_count", 32.0, false)) == 2, "半径缩到 32px 时地面门槛按比例降到 2 人")
	_check(int(_ai.call("_bomb_target_count", 28.8, true)) == 1, "半径缩到 28.8px（基准一半）时台上门槛降到 1 人")
	_check(int(_ai.call("_bomb_target_count", 96.0, false)) == 3, "半径放大到 96px 时门槛不再上调（保持 3 人）")
	var far_points: Array[Vector2] = [Vector2(168.0, 97.0), Vector2(168.0, 104.0), Vector2(172.0, 111.0)]
	var far_enemies: Array[Node2D] = []
	for point: Vector2 in far_points:
		far_enemies.append(_enemy(point, 100.0))
	await physics_frame
	_check(not bool(_ai.call("_bomb_worth_placing", _w)), "W02：半径 57.6 时 72~76px 外的三名敌人不计入投盒收益")
	for enemy: Node2D in far_enemies:
		enemy.global_position = Vector2(132.0, enemy.global_position.y)
	await physics_frame
	_check(bool(_ai.call("_bomb_worth_placing", _w)), "同一构筑下 45px 内的三名敌人仍值得投盒")
	for enemy: Node2D in far_enemies:
		enemy.global_position = Vector2(168.0, enemy.global_position.y)
	await physics_frame
	_check(not bool(_ai.call("_bomb_worth_placing", _w)), "半径不变时敌人退回圈外又变回不值得")
	_check(_gs.call("grant_effect", "w_surprise_2"), "升到惊喜II（半径回满 96）")
	_ai.get("_support").call("_prepare", 0.0)
	_check(is_equal_approx(float(_w.call("time_bomb_radius")), 96.0), "惊喜II 的真实爆炸半径 = 96")
	_check(bool(_ai.call("_bomb_worth_placing", _w)), "W02：半径 96 时同样 72~76px 的三名敌人重新计入收益")
	await _clear_enemies()

## W01：台上准心有人但枪线与投盒都无效 → 超过 ROOFTOP_BLIND_LEAVE 下台，冷却期内不再上台。
func _test_rooftop_blind_leave() -> void:
	await _clear_enemies()
	## 偏轴 8px（> 6px 真实受击半径）：准心锁得到、八向枪线打不到，单目标也不够投盒门槛。
	var blind: Node2D = _enemy(Vector2(138.0, 88.0), 100.0)
	await physics_frame
	_force_mount()
	_check(_ai.call("_aim_rooftop_box", _w) == blind, "W01 夹具前提：台上准心确实锁到了这名偏轴地面敌人")
	var elevated_frames: int = 0
	var left_at: int = -1
	for index: int in range(96):
		_ai.call("_physics_process", 1.0 / 60.0)
		await physics_frame
		if bool(_w.get("is_elevated")):
			elevated_frames += 1
		elif left_at < 0:
			left_at = index
	_check(left_at >= 0, "W01：台上零输出时真的下台了（审计现场 12.1 秒一直站着）")
	_check(left_at >= 0 and left_at <= 90, "W01：下台发生在 1.5 秒内（实际第 %d 帧）" % left_at)
	_check(float(_ai.get("_rooftop_reentry_cd")) > 0.0, "W01：下台后进入重新登台冷却（防下台—上台—再下台振荡）")
	_check(not bool(_w.get("is_elevated")), "W01：判定下台后台上状态已释放")
	## 冷却是唯一的门：手动抹掉上下台 CD 后，1 秒内仍不许 AI 自己再登台。
	_w.set("_transition_left", 0.0)
	_w.set("mount_cooldown", 0.0)
	var reentered: int = await _run_frames(60)
	_check(reentered == 0, "W01：重新登台冷却期内不再主动上台（实际台上 %d 帧）" % reentered)

## 负对照：真的能输出时不许下台。
## 这里走**枪线**分支（比投盒更稳）：把敌人放在台心正东的八向轴线上，
## `_shot_lines_up` 为真即 `engaged`，闲置计时永远清零，96 帧都不该下台。
## （投盒分支不做负对照：AI 真的会放盒子，而"自己盒子在圈内就不再放"是另一条既有规则，
##   会反过来把 bomb_ready 变成 false，测出来的就不是 W01 想验的东西了。）
func _test_rooftop_keeps_output() -> void:
	await _clear_enemies()
	## 台心 (96,80) 正东 40px：与八向枪线共线，枪线判定必须成立。
	var aligned: Node2D = _enemy(Vector2(136.0, 80.0), 100.0)
	await physics_frame
	_force_mount()
	await _run_frames(2)
	_check(bool(_ai.call("_shot_lines_up", aligned)),
		"负对照夹具前提：台心正东的敌人在八向枪线上（elevated=%s）" % str(_w.get("is_elevated")))
	_check(bool(_ai.call("_aim_rooftop_box", _w)) == true, "负对照夹具前提：台上准心锁到了这名敌人")
	var elevated_frames: int = await _run_frames(96)
	_check(elevated_frames == 96, "W01：有真实输出时不因闲置计时被赶下台（实际台上 %d/96 帧）" % elevated_frames)
