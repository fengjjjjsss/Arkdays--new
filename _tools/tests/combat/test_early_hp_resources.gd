## ===== 二三层资源基础生命、真实房间倍率与跨层隔离回归 =====
extends SceneTree

var _checks: int = 0 ## 断言总数。
var _failures: int = 0 ## 失败总数。
const BASE_HP: Dictionary = {
	"enemy_floor2_basic": 7, "enemy_floor2_bomber": 6, "enemy_floor2_shelled": 10,
	"enemy_floor2_supply": 5, "enemy_floor2_fast": 6,
	"enemy_reunion_hound": 6, "enemy_reunion_soldier": 9,
	"enemy_reunion_scavenger": 11, "enemy_reunion_rioter": 14,
	"enemy_reunion_caster": 8, "enemy_reunion_rioter_elite": 14,
	"enemy_reunion_caster_elite": 8, "enemy_skullshatterer": 164,
	"enemy_sarkaz_blade": 11, "enemy_sarkaz_greatsword": 26,
	"enemy_sarkaz_shieldman": 30, "enemy_sarkaz_caster": 13,
	"enemy_sarkaz_caster_elite": 22, "enemy_sarkaz_archer": 10,
	"enemy_sarkaz_mortar": 15, "enemy_sarkaz_centurion": 304,
	"enemy_drone_baoling": 8, "enemy_drone_weilong": 20, "enemy_drone_yaoguai": 7
}
const FIRST_HP: Dictionary = {
	"enemy_basic": 3, "enemy_bomber": 2, "enemy_shelled": 6,
	"enemy_fast": 2, "enemy_reward": 3, "enemy_boss": 100
}

## 延后执行，确保autoload已初始化。
func _initialize() -> void:
	call_deferred("_run")

## 记录实际失败，退出码与汇总一致。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("EARLY_HP_FAIL: " + label)

## 验证配置与正式场景都指向同一基础值，且场景出生不写坏共享资源。
func _check_enemy(room: Node, key: String, expected: int) -> void:
	var config: Resource = load(EnemyPaths.config_path(key)) as Resource
	var packed: PackedScene = load(EnemyPaths.scene_path(key)) as PackedScene
	_check(config != null and packed != null, key + " 正式资源与场景可加载")
	if config == null or packed == null:
		return
	var base: int = int(config.get("max_hp"))
	var enemy: Node2D = packed.instantiate() as Node2D
	_check(enemy.get("config") == config, key + " 场景使用正式配置")
	enemy.position = Vector2(248, 104)
	room.add_child(enemy)
	enemy.set_process(false)
	enemy.set_physics_process(false)
	_check(int(enemy.get("max_hp")) == expected and is_equal_approx(float(enemy.get("current_hp")), float(expected)), key + " 入树生命=" + str(expected))
	_check(int(config.get("max_hp")) == base, key + " 共享资源不被倍率改写")
	enemy.call_deferred("queue_free")

## 切换到真实房间，关闭自动处理以稳定观察出生数值。
func _open_room(path: String) -> Node:
	change_scene_to_file(path)
	await scene_changed
	for index: int in range(5):
		await process_frame
	var room: Node = current_scene
	for node: Node in room.find_children("*", "", true, false):
		node.set_process(false)
		node.set_physics_process(false)
	room.set_process(false)
	room.set_physics_process(false)
	for enemy: Node in get_nodes_in_group(&"enemy"):
		enemy.call_deferred("queue_free")
	await process_frame
	return room

## 逐份检查实际波次，二三层不能继续引用第一层共用虫场景。
func _check_waves() -> void:
	var count: int = 0
	for name: String in DirAccess.get_files_at("res://resources/config"):
		if not name.ends_with(".tres") or not name.contains("wave") or not (name.begins_with("floor2_") or name.begins_with("chapter3_")):
			continue
		count += 1
		var source: String = FileAccess.get_file_as_string("res://resources/config/" + name)
		for old_key: String in ["enemy_basic", "enemy_bomber", "enemy_shelled"]:
			_check(not source.contains("/common/" + old_key + ".tscn"), name + " 不引用旧" + old_key)
		_check(load("res://resources/config/" + name) != null, name + " 替换后仍可加载")
	_check(count > 100, "覆盖全部二三层普通及难图波次")

## 验证基础资源、实际二三层倍率与第一层隔离。
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	var neutral: Node2D = Node2D.new()
	root.add_child(neutral)
	current_scene = neutral
	for key: String in BASE_HP:
		var config: Resource = load(EnemyPaths.config_path(key)) as Resource
		_check(config != null and int(config.get("max_hp")) == int(BASE_HP[key]), key + " 基础HP+4")
		if config == null:
			continue
		var expected: int = roundi(float(BASE_HP[key]) * float(config.get("elite_hp_multiplier"))) if bool(config.get("is_elite")) else int(BASE_HP[key])
		_check_enemy(neutral, key, expected)
	for key: String in FIRST_HP:
		_check_enemy(neutral, key, int(FIRST_HP[key]))
	_check_waves()
	await process_frame
	var floor2: Node = await _open_room("res://scene/floor2/floor2_arena.tscn")
	_check(is_equal_approx(float(floor2.get_meta(&"ordinary_enemy_hp_multiplier")), 1.25), "正式第二层保留1.25倍率")
	for row: Array in [["enemy_reunion_hound", 5], ["enemy_floor2_basic", 9], ["enemy_floor2_bomber", 8], ["enemy_floor2_shelled", 13], ["enemy_floor2_fast", 8], ["enemy_floor2_supply", 5], ["enemy_reunion_caster", 10], ["enemy_reunion_caster_elite", 20], ["enemy_reunion_rioter_elite", 35], ["enemy_skullshatterer", 164]]:
		_check_enemy(floor2, str(row[0]), int(row[1]))
	var third: Node = await _open_room("res://scene/chapter3/chapter3_sandridge.tscn")
	_check(is_equal_approx(float(third.get_meta(&"ordinary_enemy_hp_multiplier")), 2.0), "正式第三层保留2倍普通生命")
	for row: Array in [["enemy_reunion_hound", 12], ["enemy_reunion_rioter", 28], ["enemy_sarkaz_caster", 13], ["enemy_sarkaz_caster_elite", 22], ["enemy_drone_baoling", 8], ["enemy_drone_weilong", 20], ["enemy_drone_yaoguai", 7]]:
		_check_enemy(third, str(row[0]), int(row[1]))
	var boss_room: Node = await _open_room("res://scene/chapter3/chapter3_heart.tscn")
	_check(is_equal_approx(float(boss_room.get_meta(&"boss_hp_multiplier")), 1.0), "百夫长终局保留Boss倍率豁免")
	_check_enemy(boss_room, "enemy_sarkaz_centurion", 304)
	var first: Node = await _open_room("res://scene/floor1/floor1_0.tscn")
	for key: String in FIRST_HP:
		_check_enemy(first, key, int(FIRST_HP[key]))
	for key: String in BASE_HP:
		_check(int((load(EnemyPaths.config_path(key)) as Resource).get("max_hp")) == int(BASE_HP[key]), key + " 跨房后基础资源未污染")
	for row: Array in [["weilong", 16], ["yaoguai", 3]]:
		var fourth_copy: Resource = load("res://resources/enemies/common/chapter4_%s.tres" % str(row[0])) as Resource
		_check(fourth_copy != null and int(fourth_copy.get("max_hp")) == int(row[1]), "第四层独立飞机保留原生命 " + str(row[0]))
	var fifth: Script = load("res://scene/chapter5/chapter5_room.gd") as Script
	var defaults: Node = fifth.new() as Node
	_check(int(defaults.get("enemy_hp_bonus")) == 4 and is_equal_approx(float(defaults.get("enemy_defense_bonus")), 0.5) and is_equal_approx(float(defaults.get("enemy_magic_resistance_bonus")), 0.5), "第五层独立环境仍为4HP/0.5物防/0.5法抗")
	defaults.free()
	await process_frame
	current_scene.queue_free()
	await process_frame
	for audio: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		audio.call("stop")
		audio.set("stream", null)
	await create_timer(0.2).timeout
	print("EARLY_HP_RESOURCES_%s: checks=%d failures=%d" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(0 if _failures == 0 else 1)
