## ===== 第五层 P1：兵种、编队、素材与第四层隔离回归 =====
## Run with Godot --headless --path . --script res://_tools/tests/chapter5/test_chapter5_units.gd
## 只用鸭子类型与运行时 load()，不在 --script 入口静态引用 Enemy/Player。
extends SceneTree

## 第四层兵种目录、演员配置与门战规则的基线摘要（第五层扩展前采集，排除第五层新增字段）。
const CHAPTER4_DIGEST: String = "4fa55474afe8f6b43870793fed6ecd4562d984107007b488bc254714de6fa8a3" ## 2026-10-21 重设：第四层专属小怪HP+6、精英攻击/炮伤取0.5倍数。
const CHAPTER5_FIELDS: Array[String] = ["weapon_mode", "min_attack_range", "fuse_seconds", "wreck_kind", "wreck_hp"]
## 设计文档第3.3节：代号 -> 精确组成。
const EXPECTED: Dictionary = {
"P": {"police_melee":2, "police_ranged":2}, "R": {"rhodes_melee":2, "rhodes_defender":1, "rhodes_sniper":1, "rhodes_caster":1},
"S": {"police_melee":6}, "B": {"police_ranged":6}, "M": {"police_melee":4, "police_ranged":4},
"G": {"rhodes_defender":4, "rhodes_melee":2, "rhodes_sniper":2, "rhodes_caster":2, "rhodes_elite":1},
"C": {"armored_car":1, "police_melee":3, "police_ranged":3}, "H": {"helicopter":1, "police_melee":2, "police_ranged":2},
"W": {"weilong":2}, "L": {"arts_master":1, "yaoguai":4}, "A": {"helicopter":1, "weilong":2, "arts_master":2},
"q": {"police_melee":2, "police_ranged":2, "c5_police_mortar":1}, "Q": {"police_melee":2, "police_ranged":1, "c5_police_mortar":2},
"F": {"police_melee":4, "police_ranged":2, "c5_police_mortar":2}, "D": {"c5_hound_elite":6},
"E": {"c5_shelled_elite":4, "police_ranged":2}, "X": {"c5_bomber_elite":3, "c5_shelled_elite":2},
"U": {"c5_hound_elite":4, "c5_shelled_elite":2, "c5_bomber_elite":2, "police_ranged":2},
"T": {"c5_armored_car_elite":1, "police_melee":2, "police_ranged":2, "c5_police_mortar":1},
"V": {"c5_armored_car_elite":1, "c5_police_mortar":2, "police_melee":3, "police_ranged":2},
"J": {"c5_helicopter_elite":1, "weilong":2, "arts_master":1, "yaoguai":4},
"Z": {"c5_helicopter_elite":1, "weilong":2, "arts_master":2, "yaoguai":6},
"K": {"c5_rhodes_defender_elite":1, "rhodes_defender":2, "rhodes_sniper":2, "rhodes_caster":1}
}
## 精英派生只乘一次后的实际生命（文档第3.1节初值）。
const EXPECTED_HP: Dictionary = {"c5_armored_car_elite":48.0, "c5_helicopter_elite":68.0, "c5_rhodes_defender_elite":23.0,
	"c5_hound_elite":4.0, "c5_shelled_elite":12.0, "c5_bomber_elite":5.0, "c5_police_mortar":12.0}
var _checks: int = 0
var _failures: int = 0
var _room: Node2D = null

## 等 autoload 就绪后开始。
func _initialize() -> void:
	_run.call_deferred()

## 记录断言，失败不终止后续独立检查。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("CHAPTER5_UNITS_FAIL: " + label)

## 依次执行目录、素材、实例化与战斗行为检查。
func _run() -> void:
	_test_catalog()
	_test_frames()
	_test_chapter4_digest()
	await _test_spawn_all()
	await _test_mortar()
	await _test_mortar_cancel_and_range()
	await _test_air_rules()
	await _test_bomber()
	await _test_melee_adaptation()
	print("CHAPTER5_UNITS_RESULT: checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)

## 23 个编队的精确组成、分类与第四层模板复用边界。
func _test_catalog() -> void:
	var catalog: Script = load("res://resources/config/chapter5_unit_catalog.gd") as Script
	var codes: Dictionary = catalog.get("CODES") as Dictionary
	_check(codes.size() == 23, "23 formation codes")
	var ids: Array = catalog.call("hostile_template_ids")
	_check(ids.size() == 23 and _unique(ids), "23 distinct runtime template ids")
	var unit_catalog: Script = load("res://resources/config/chapter4_unit_catalog.gd") as Script
	for code: String in EXPECTED:
		var id: String = str(codes[code])
		var roster: Array = catalog.call("roster", id, 12345)
		var counts: Dictionary = {}
		for actor: Variant in roster:
			counts[str(actor)] = int(counts.get(str(actor), 0)) + 1
		_check(counts == EXPECTED[code], "%s %s exact roster %s" % [code, id, str(counts)])
		var definition: Dictionary = unit_catalog.call("template", id)
		_check(not definition.is_empty() and str(definition.get("category", "")).length() > 0, code + " template resolves through chapter-four catalog")
		for actor: Variant in roster:
			_check(unit_catalog.call("actor_config", str(actor)) != null, "%s actor %s resolves" % [code, str(actor)])
		if id.begins_with("c5_") and roster.has("c5_police_mortar"):
			_check(str(roster.back()) == "c5_police_mortar", code + " mortar sits in the rear slot")
	_check(str(codes["K"]) == "c5_strong_group_commander6", "commander placeholder formation")
	var support: Dictionary = catalog.call("support_squad", "c5_support_mortar", 1)
	_check((support["roster"] as Array).size() == 4 and str((support["roster"] as Array)[0]) == "c5_support_mortar", "C045 extends default support squad by one base member")

## 运行时素材：动画行与帧数按真实源图行。
func _test_frames() -> void:
	var expect: Dictionary = {
		"res://resources/animation/floor5/lungmen_police_mortar_frames.tres": {"move":8, "attack":6, "recover":2, "idle":8, "down":8},
		"res://resources/animation/floor5/fortress_steel_frames.tres": {"idle":4, "fire":4, "door":4, "damage":4},
		"res://resources/animation/floor5/fortress_sandstone_frames.tres": {"idle":4, "fire":4, "door":4, "damage":4},
		"res://resources/animation/floor5/lungmen_helicopter_elite_frames.tres": {"idle":8, "attack":8, "move":8, "down":8},
		"res://resources/animation/floor5/lungmen_armored_car_elite_frames.tres": {"idle":8, "attack":8, "move":8}}
	for path: String in expect:
		var frames: SpriteFrames = load(path) as SpriteFrames
		_check(frames != null, path + " loads")
		if frames == null:
			continue
		for animation: String in expect[path]:
			_check(frames.has_animation(animation) and frames.get_frame_count(animation) == int(expect[path][animation]), "%s %s frame count" % [path.get_file(), animation])
	var tiles: TileSet = load("res://resources/floor5_tileset.tres") as TileSet
	_check(tiles != null and tiles.tile_size == Vector2i(16, 16) and tiles.get_source_count() == 4, "floor5 tileset 16px with static, dynamic, material-blend and door-preview sources")
	var mortar: SpriteFrames = load("res://resources/animation/floor5/lungmen_police_mortar_frames.tres") as SpriteFrames
	var attack_seconds: float = float(mortar.get_frame_count("attack")) / mortar.get_animation_speed("attack")
	_check(absf(attack_seconds - 0.9) < 0.01, "mortar attack animation is the 0.9s warned windup")
	var police: Texture2D = load("res://resources/texture/floor4/enemies/lungmen_police_ranged_move.png") as Texture2D
	var packed: Texture2D = load("res://resources/texture/floor5/enemies/lungmen_police_mortar_move.png") as Texture2D
	_check(police.get_height() == packed.get_height(), "mortar police uses the same 64px police frame grid")

## 第四层目录输出与第五层扩展前逐行一致（只排除第五层新增字段）。
func _test_chapter4_digest() -> void:
	var catalog: Script = load("res://resources/config/chapter4_unit_catalog.gd") as Script
	var lines: PackedStringArray = PackedStringArray()
	var ids: Array = catalog.call("template_ids")
	ids.sort()
	var actors: Dictionary = {}
	for id: Variant in ids:
		for seed_value: int in [0, 7, 10000, 123456]:
			var roster: Array = catalog.call("roster", str(id), seed_value)
			lines.append("%s|%d|%s" % [str(id), seed_value, ",".join(PackedStringArray(roster))])
			for actor: Variant in roster:
				actors[str(actor)] = true
		lines.append("T|%s|%s" % [str(id), JSON.stringify(catalog.call("template", str(id)), "", true)])
	for extra: String in ["rhodes_elite", "rhodes_elite_placeholder", "armored_car_elite", "helicopter_elite", "police_melee_elite", "rhodes_defender_elite", "support_placeholder", "support_hound", "support_raider"]:
		actors[extra] = true
	var keys: Array = actors.keys()
	keys.sort()
	for key: Variant in keys:
		var config: Resource = catalog.call("actor_config", str(key)) as Resource
		var fields: PackedStringArray = PackedStringArray()
		for property: Dictionary in config.get_property_list():
			if int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE and not CHAPTER5_FIELDS.has(str(property["name"])):
				var value: Variant = config.get(str(property["name"]))
				if value is Resource:
					value = (value as Resource).resource_path
				elif value is Array:
					var parts: Array = []
					for item: Variant in value:
						parts.append((item as Resource).resource_path if item is Resource else item)
					value = parts
				fields.append("%s=%s" % [str(property["name"]), str(value)])
		lines.append("A|%s|%s" % [str(key), ";".join(fields)])
	var rules: Resource = load("res://resources/config/chapter4_battle_rules.tres")
	for name: String in ["capture_required", "last_capture_required", "recapture_seconds", "support_interval", "batch_gap_seconds", "max_hostile_units", "max_support_units"]:
		lines.append("R|%s|%s" % [name, str(rules.get(name))])
	var digest: String = "\n".join(lines).sha256_text()
	_check(digest == CHAPTER4_DIGEST, "chapter-four catalog, actor configs and battle rules unchanged by chapter five (actual %s)" % digest)

## 开阔沙地测试房：真实 floor5 瓦片与地面路线网格。
func _new_room() -> void:
	if _room != null:
		_room.queue_free()
		await process_frame
	_room = Node2D.new()
	_room.name = "Chapter5UnitTestRoom"
	var ground: TileMapLayer = TileMapLayer.new()
	ground.name = "GroundTileMapLayer"
	ground.tile_set = load("res://resources/floor5_tileset.tres") as TileSet
	for y: int in range(40):
		for x: int in range(60):
			var wall: bool = x == 0 or y == 0 or x == 59 or y == 39
			ground.set_cell(Vector2i(x, y), 0, Vector2i(0, 4) if wall else Vector2i(0, 0))
	_room.add_child(ground)
	root.add_child(_room)
	current_scene = _room
	await physics_frame

## 真实编队实例化；passive=true 时成员不出手，只作为可被攻击的目标。
func _spawn(template_id: String, team: String, point: Vector2, roster: Array, passive: bool = false) -> Node2D:
	var unit: Node2D = (load("res://scene/chapter4/chapter4_unit.gd") as Script).new() as Node2D
	unit.call("setup", template_id, team, 4242)
	unit.call("set_authored_roster", roster)
	unit.position = point
	unit.set("goal_position", point)
	_room.add_child(unit)
	if passive:
		for member: Node in unit.get("members"):
			var data: Resource = (member.get("actor_data") as Resource).duplicate()
			data.set("attacks_enabled", false)
			member.set("actor_data", data)
			member.set("config", data)
	return unit

## 等待若干物理帧。
func _wait(frames: int) -> void:
	for index: int in range(frames):
		await physics_frame

## 每个编队真实出生：人数一致，精英只乘一次。
func _test_spawn_all() -> void:
	await _new_room()
	var catalog: Script = load("res://resources/config/chapter5_unit_catalog.gd") as Script
	var codes: Dictionary = catalog.get("CODES") as Dictionary
	var x: float = 80.0
	var units: Array[Node2D] = []
	for code: String in EXPECTED:
		var id: String = str(codes[code])
		var roster: Array = catalog.call("roster", id, 1)
		var unit: Node2D = _spawn(id, "enemy", Vector2(x, 320.0), roster, true)
		units.append(unit)
		x += 36.0
	await _wait(3)
	var seen_hp: Dictionary = {}
	for unit: Node2D in units:
		var members: Array = unit.get("members")
		_check(members.size() == (unit.get("_roster") as Array).size(), str(unit.get("template_id")) + " every roster member instantiated")
		for member: Node in members:
			var actor_id: String = str((member.get("actor_data") as Resource).get("actor_id"))
			var key: String = str(member.name).get_slice("_", 2) if str(member.name).count("_") >= 2 else ""
			var roster_id: String = str(member.name).substr(str(member.name).find("_", 7) + 1)
			if EXPECTED_HP.has(roster_id):
				seen_hp[roster_id] = float(member.get("current_hp"))
			if roster_id in ["c5_armored_car_elite", "c5_helicopter_elite"]:
				_check(str((member.get("actor_data") as Resource).get("wreck_kind")) != "", roster_id + " registers a persistent wreck kind")
				_check(((member.get("actor_data") as Resource).get("enemy_frames") as Resource).resource_path.contains("floor5"), roster_id + " uses dark-red elite artwork")
			_check(not key.is_empty() or actor_id.length() > 0, "member identity")
	for roster_id: String in EXPECTED_HP:
		_check(is_equal_approx(float(seen_hp.get(roster_id, -1.0)), float(EXPECTED_HP[roster_id])), "%s live HP %.2f == %.2f (multiplier applied once)" % [roster_id, float(seen_hp.get(roster_id, -1.0)), float(EXPECTED_HP[roster_id])])
	var car: Resource = (load("res://resources/config/chapter5_unit_catalog.gd") as Script).call("actor_config", "c5_armored_car_elite") as Resource
	_check(is_equal_approx(float(car.get("attack_damage")), 1.5) and is_equal_approx(float(car.get("shell_damage")), 3.0) and is_equal_approx(float(car.get("defense")), 3.5), "elite car attack/shell x1.2 rounded up to half points and +0.5 armour once")
	var hound: Resource = (load("res://resources/config/chapter5_unit_catalog.gd") as Script).call("actor_config", "c5_hound_elite") as Resource
	_check(is_equal_approx(float(hound.get("move_speed")), 79.2) and is_equal_approx(float(hound.get("attack_damage")), 1.0), "elite hound speed x1.1 and attack rounded up to1")

## 首个炮手成员。
func _first_member(unit: Node2D) -> Node:
	var members: Array = unit.get("members")
	return members[0] if not members.is_empty() else null

## 当前房内的第四章炮弹节点。
func _shells() -> Array[Node]:
	var result: Array[Node] = []
	for child: Node in _room.get_children():
		if child.get_script() != null and str((child.get_script() as Script).resource_path).ends_with("chapter4_shell.gd"):
			result.append(child)
	return result

## 军警炮：0.9 秒预警锁定落点后发射，飞行 0.7 秒、半径 28、伤害 2.5。
func _test_mortar() -> void:
	await _new_room()
	var target: Node2D = _spawn("c5_support_assault", "support", Vector2(500, 320), ["support_soldier"], true)
	var gunner: Node2D = _spawn("c5_weak_squad_mortar_cover5", "enemy", Vector2(340, 320), ["c5_police_mortar"])
	var actor: Node = _first_member(gunner)
	var weapon: Node = actor.get("weapon") as Node
	var begun: int = -1
	var released: int = -1
	var locked: Vector2 = Vector2(INF, INF)
	for frame: int in range(240):
		await physics_frame
		if begun < 0 and str(weapon.get("kind")) == "mortar":
			begun = frame
			locked = weapon.call("telegraph_point") as Vector2
		if released < 0 and not _shells().is_empty():
			released = frame
			break
	_check(begun >= 0 and released > begun, "mortar starts a warned windup and later releases a shell")
	var windup: float = float(released - begun) / float(Engine.physics_ticks_per_second)
	_check(windup >= 0.8 and windup <= 1.05, "windup %.2fs matches 0.9s warning" % windup)
	_check(locked.is_finite() and locked.distance_to(((_first_member(target) as Node2D).get_node("CollisionShape2D") as Node2D).global_position) < 2.0, "landing point locked at target when the windup began")
	if not _shells().is_empty():
		var shell: Node = _shells()[0]
		_check(is_equal_approx(float(shell.get("duration")), 0.7), "mortar flight 0.7s")
		_check(is_equal_approx(float(shell.get("blast_radius")), 28.0), "mortar blast radius 28px")
		_check(is_equal_approx(float(shell.get("damage")), 2.5), "mortar shell damage 2.5")
	var soldier: Node = _first_member(target)
	var before: float = float(soldier.get("current_hp"))
	await _wait(60)
	_check(float(soldier.get("current_hp")) < before, "landing blast damages the opposing support")

## 眩晕取消未释放的炮击；最小射程内转移、不起手。
func _test_mortar_cancel_and_range() -> void:
	await _new_room()
	_spawn("c5_support_assault", "support", Vector2(500, 320), ["support_soldier"], true)
	var gunner: Node2D = _spawn("c5_weak_squad_mortar_cover5", "enemy", Vector2(340, 320), ["c5_police_mortar"])
	var actor: Node = _first_member(gunner)
	var weapon: Node = actor.get("weapon") as Node
	for frame: int in range(120):
		await physics_frame
		if str(weapon.get("kind")) == "mortar":
			break
	actor.call("apply_stun", 1.5)
	await _wait(80)
	_check(_shells().is_empty(), "stun during windup cancels the unreleased shell")
	await _new_room()
	var close_target: Node2D = _spawn("c5_support_assault", "support", Vector2(400, 320), ["support_soldier"], true)
	var near: Node2D = _spawn("c5_weak_squad_mortar_cover5", "enemy", Vector2(370, 320), ["c5_police_mortar"])
	var near_actor: Node2D = _first_member(near) as Node2D
	var start_gap: float = near_actor.global_position.distance_to((_first_member(close_target) as Node2D).global_position)
	var started: bool = false
	for frame: int in range(90):
		await physics_frame
		if str((near_actor.get("weapon") as Node).get("kind")) != "idle":
			started = true
	_check(not started, "mortar never fires inside its 64px minimum range")
	_check(near_actor.global_position.distance_to((_first_member(close_target) as Node2D).global_position) > start_gap + 4.0, "mortar relocates away from a close target")

## 对空：炮手与近战虫犬不选空中目标，远程弩警可以。
func _test_air_rules() -> void:
	await _new_room()
	var air: Node2D = _spawn("c5_support_assault", "support", Vector2(420, 320), ["yaoguai"], true)
	var mortar: Node2D = _spawn("c5_weak_squad_mortar_cover5", "enemy", Vector2(300, 320), ["c5_police_mortar"])
	var hound: Node2D = _spawn("c5_strong_squad_hound_elite6", "enemy", Vector2(380, 320), ["c5_hound_elite"])
	var ranged: Node2D = _spawn("weak_squad_police4", "enemy", Vector2(300, 360), ["police_ranged"])
	await _wait(4)
	_check(bool((_first_member(air) as Node).get("is_air")), "fixture target is airborne")
	_check((_first_member(mortar) as Node).call("choose_target") == null, "mortar ignores aircraft")
	_check((_first_member(hound) as Node).call("choose_target") == null, "elite hound melee ignores aircraft")
	_check((_first_member(ranged) as Node).call("choose_target") == _first_member(air), "crossbow police can still engage aircraft")

## 自爆虫：引信后爆炸一次、范围友伤；被击杀也只爆一次。
func _test_bomber() -> void:
	await _new_room()
	var victims: Node2D = _spawn("c5_support_assault", "support", Vector2(400, 320), ["support_soldier", "support_soldier"], true)
	var bomber_unit: Node2D = _spawn("c5_strong_squad_breach5", "enemy", Vector2(372, 320), ["c5_bomber_elite"])
	var ally: Node2D = _spawn("weak_squad_police4", "enemy", Vector2(372, 290), ["police_melee"], true)
	var bomber: Node = _first_member(bomber_unit)
	var fused: bool = false
	for frame: int in range(240):
		await physics_frame
		if not is_instance_valid(bomber) or bool(bomber.get("is_dead")):
			break
		if float((bomber.get("weapon") as Node).call("fuse_progress")) >= 0.0:
			fused = true
	_check(fused, "bomber shows a fuse warning before exploding")
	_check(not is_instance_valid(bomber) or bool(bomber.get("is_dead")), "bomber dies by its own blast")
	var hurt: int = 0
	for member: Node in victims.get("members"):
		if is_instance_valid(member) and is_equal_approx(float(member.get("current_hp")), 4.0):
			hurt += 1
	_check(hurt == 2, "blast deals exactly one 1-point hit to each nearby support")
	var police: Node = _first_member(ally)
	_check(is_instance_valid(police) and is_equal_approx(float(police.get("current_hp")), 15.5), "prototype friendly fire reaches nearby hostile infantry")
	await _new_room()
	var second_victims: Node2D = _spawn("c5_support_assault", "support", Vector2(420, 320), ["support_soldier"], true)
	var second: Node2D = _spawn("c5_strong_squad_breach5", "enemy", Vector2(400, 320), ["c5_bomber_elite"], true)
	await _wait(2)
	var second_bomber: Node = _first_member(second)
	second_bomber.call("_take_damage", 50.0, null, &"direct")
	second_bomber.call("_die")
	await _wait(3)
	_check(is_equal_approx(float((_first_member(second_victims) as Node).get("current_hp")), 4.0), "death blast and self-destruct are mutually exclusive (one hit)")

## 精英犬/虫沿既有阵营适配近战：真实攻击对方支援。
func _test_melee_adaptation() -> void:
	await _new_room()
	var target: Node2D = _spawn("c5_support_assault", "support", Vector2(420, 320), ["support_defender"], true)
	_spawn("c5_strong_squad_hound_elite6", "enemy", Vector2(380, 320), ["c5_hound_elite"])
	_spawn("c5_strong_phalanx_shell_cover6", "enemy", Vector2(380, 350), ["c5_shelled_elite"])
	var defender: Node = _first_member(target)
	var before: float = float(defender.get("current_hp"))
	await _wait(240)
	_check(float(defender.get("current_hp")) < before, "elite hound/shelled melee hits the opposing support")

## 数组元素无重复。
func _unique(values: Array) -> bool:
	var seen: Dictionary = {}
	for value: Variant in values:
		if seen.has(value):
			return false
		seen[value] = true
	return true
