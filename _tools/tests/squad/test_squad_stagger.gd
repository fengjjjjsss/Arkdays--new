## ===== 出生点小队开始等待（start_delay）验证 =====
## 1) 全流程观察挑出的拥挤房：每波第 1 队立即出、第 n 队 (n-1)×档位迟到；最宽松的 2-1 不动。
## 2) 2-8 真实房间：第二队（SpawnPoint3）在 8 秒等待前附近不能有人，9 秒后必须出现。
## 运行: godot --headless --path . --script res://_tools/tests/squad/test_squad_stagger.gd
extends SceneTree

var _checks: int = 0
var _failures: int = 0

func _initialize() -> void:
	call_deferred("_run")

func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("SQUAD_STAGGER_FAIL: " + label)

## 该点附近是否有敌人。
func _enemies_near(room: Node2D, point: Vector2, radius: float) -> int:
	var count: int = 0
	for node: Node in room.get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Node2D = node as Node2D
		if enemy != null and not bool(enemy.get("is_dead")) and enemy.global_position.distance_to(point) <= radius:
			count += 1
	return count

func _run() -> void:
	await process_frame
	var game_state: Node = root.get_node("GameState")
	game_state.call("reset_run")
	game_state.set("skullshatterer_unlocked", true)

	## 1) 资源口径：2-8 第一队 0、第二队 8；其它房间完全不写这个字段。
	var wave: Resource = load("res://resources/config/chapter3_wave_8_1.tres") as Resource
	var groups: Array = wave.get("spawn_groups") as Array
	_check(groups.size() == 2, "2-8 第一波有两个出生点小队（实际 %d）" % groups.size())
	if groups.size() == 2:
		_check(is_equal_approx(float(groups[0].get("start_delay")), 0.0), "第一队不等待（start_delay=0）")
		_check(is_equal_approx(float(groups[1].get("start_delay")), 8.0), "第二队等待 8 秒")
	## 波次文件 chapter3_wave_<房号>_<波号>：只有 2-1（峰值 9）保持原样，其余拥挤房已放缓。
	for index: int in range(1, 10):
		var plain_path: String = "res://resources/config/chapter3_wave_1_%d.tres" % index
		if not ResourceLoader.exists(plain_path):
			continue
		var plain: Resource = load(plain_path) as Resource
		var clean: bool = true
		for group: Resource in plain.get("spawn_groups") as Array:
			if not is_equal_approx(float(group.get("start_delay")), 0.0):
				clean = false
		_check(clean, "%s 全部出生点保持默认 0（最宽松的 2-1 不动）" % plain_path.get_file())
	var staggered: int = 0
	for index: int in range(1, 7):
		var resource: Resource = load("res://resources/config/chapter3_wave_8_%d.tres" % index) as Resource
		for group: Resource in resource.get("spawn_groups") as Array:
			if float(group.get("start_delay")) > 0.0:
				staggered += 1
	_check(staggered == 6, "2-8 六波各有一队被错开（实际 %d）" % staggered)
	## 全流程观察后挑出的最挤几关：首队 0、第二队按档位等待。
	var expected: Dictionary = {"chapter3_wave_6_1": 8.0, "chapter3_wave_7_1": 8.0, "chapter3_wave_8_1": 8.0,
								"chapter3_wave_2_1": 6.0, "chapter3_wave_3_1": 6.0, "chapter3_wave_4_1": 6.0,
								"chapter3_wave_5_1": 6.0}
	for wave_name: String in expected:
		var hot_wave: Resource = load("res://resources/config/%s.tres" % wave_name) as Resource
		var hot_groups: Array = hot_wave.get("spawn_groups") as Array
		var want: float = float(expected[wave_name])
		_check(hot_groups.size() >= 2 and is_equal_approx(float(hot_groups[0].get("start_delay")), 0.0),
				"%s 首队不等待" % wave_name)
		_check(hot_groups.size() >= 2 and is_equal_approx(float(hot_groups[1].get("start_delay")), want),
				"%s 第二队等待 %.0f 秒（实际 %s）" % [wave_name, want, str(hot_groups[1].get("start_delay") if hot_groups.size() >= 2 else "-")])
	## 每波小队依次迟到：第 1 队 0，第 n 队 (n-1)×档位。
	var tiers: Dictionary = {"chapter3_wave_6_": 8.0, "chapter3_wave_7_": 8.0, "chapter3_wave_8_": 8.0,
							"chapter3_wave_2_": 6.0, "chapter3_wave_3_": 6.0, "chapter3_wave_4_": 6.0,
							"chapter3_wave_5_": 6.0}
	var hot_total: int = 0
	var wave_total: int = 0
	var order_ok: int = 0
	for prefix: String in tiers:
		var tier: float = float(tiers[prefix])
		for index: int in range(1, 12):
			var candidate: String = "res://resources/config/%s%d.tres" % [prefix, index]
			if not ResourceLoader.exists(candidate):
				continue
			wave_total += 1
			var resource: Resource = load(candidate) as Resource
			var hot_groups_list: Array = resource.get("spawn_groups") as Array
			var ordered: bool = hot_groups_list.size() >= 2 and is_equal_approx(float(hot_groups_list[0].get("start_delay")), 0.0)
			for slot: int in range(hot_groups_list.size()):
				var delay: float = float(hot_groups_list[slot].get("start_delay"))
				if delay > 0.0:
					hot_total += 1
				if slot >= 1 and not is_equal_approx(delay, tier * float(slot)):
					ordered = false
			if ordered:
				order_ok += 1
	_check(order_ok == wave_total, "热点房 %d/%d 波的小队等待与档位完全一致" % [order_ok, wave_total])
	## 各房删去第二波后少了 6 个错开小队（原 60）；2026-10-22 二三层压缩波次后再少 9 个；2026-11-03 一二三层再删波后再少 8 个；风蚀峡谷加一波后多 1 个。
	_check(hot_total == 38, "热点房间共错开 %d 个小队（应为 38）" % hot_total)

	## 2) 真实房间：第二队出生点（SpawnPoint3）在 8 秒前不能有人。
	change_scene_to_file("res://scene/chapter3/chapter3_heart.tscn")
	await scene_changed
	var room: Node2D = current_scene as Node2D
	for index: int in range(10):
		await process_frame
		await physics_frame
	var manager: Node = room.get_node("MainlineSquad")
	var ui: Node = room.get_node("UI")
	if bool(ui.get("level_intro_playing")):
		await ui.level_intro_finished
	if bool(manager.get("cinematic")):
		manager.call("_finish_story")
	var second_point: Vector2 = (room.get_node("SpawnPoint3") as Node2D).global_position
	var before_delay: int = 0
	var after_delay: int = 0
	var first_group_early: int = 0
	for frame: int in range(int(20.0 * 60.0)):
		await physics_frame
		var seconds: float = float(frame) / 60.0
		if seconds < 7.0:
			before_delay = maxi(before_delay, _enemies_near(room, second_point, 56.0))
			var first_point: Vector2 = (room.get_node("SpawnPoint1") as Node2D).global_position
			first_group_early = maxi(first_group_early, _enemies_near(room, first_point, 56.0))
		elif seconds >= 9.0:
			after_delay = maxi(after_delay, _enemies_near(room, second_point, 56.0))
	_check(first_group_early > 0, "第一队在开场就出现（%d 名）" % first_group_early)
	_check(before_delay == 0, "第二队出生点 7 秒内空无一人（实际 %d）" % before_delay)
	_check(after_delay > 0, "第二队在 8 秒等待后才出现（9 秒后 %d 名）" % after_delay)
	print("SQUAD_STAGGER_%s checks=%d failures=%d" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	## 退出前拆干净：房间、场景引用和仍在播的 BGM，否则 Godot 会报"resources still in use"。
	current_scene = null
	room.queue_free()
	room = null
	manager = null
	ui = null
	for frame: int in range(8):
		await process_frame
	for node: Node in root.get_node("AudioManager").get_children():
		if node is AudioStreamPlayer:
			(node as AudioStreamPlayer).stop()
			(node as AudioStreamPlayer).stream = null
	OS.delay_msec(80)
	quit(0 if _failures == 0 else 1)
