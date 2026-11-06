## ===== 碎骨·迷彩 I/II/III 专项：高台闪避概率、保护顺序、III 双抗代价与必杀边界 =====
## 运行: godot --headless --path . --script res://_tools/tests/actors/test_skull_camouflage.gd
##
## 用三人碎骨训练场的真实 SkullActor、真实高台与真实 take_damage 入口；
## 概率边界通过 camouflage_roll_source 注入固定 roll，不做大量随机试验。不读写正式存档。
extends SceneTree

const PLATFORM_WATCH_PATH: String = "res://scene/chapter4/chapter4_platform_watch.gd" ## 运行时 load：--script 入口不能 preload 依赖 autoload 的脚本

var _checks: int = 0
var _failures: int = 0
var _gs: Node = null
var _room: Node = null
var _skull: Node = null
var _w: Node = null
var _members: Array = []
var _roll: float = 0.0 ## 注入给迷彩的固定 roll
var _rolls: int = 0 ## 迷彩实际掷骰次数
var _hp_events: int = 0 ## hp_changed 信号次数（受伤事件）

## autoload 就绪后载入训练场。
func _initialize() -> void:
	call_deferred("_run")

## 断言计数；失败用 push_error 让执行器识别。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("SKULL_CAMO_FAIL: " + label)

## 注入的掷骰来源：返回当前 _roll 并计数。
func _next_roll() -> float:
	_rolls += 1
	return _roll

## 受伤事件计数。
func _on_hp_changed(_value: Variant) -> void:
	_hp_events += 1

## 停止AI和角色自动帧。
func _freeze() -> void:
	_room.set_process(false)
	_room.set_physics_process(false)
	for actor: Node in _members:
		actor.set_physics_process(false)
		actor.set("ai_move_input", Vector2.ZERO)
		actor.set("ai_shoot_input", Vector2.ZERO)
	for ai: Node in _room.get("_ais"):
		ai.set_physics_process(false)

## 训练场内的地图高台。
func _platform() -> Node2D:
	for node: Node in _room.find_children("*", "StaticBody2D", true, false):
		if node.has_method("try_mount"):
			return node as Node2D
	return null

## 用正式上台入口登台，并结束过渡与冷却以便连续测试。
func _mount() -> void:
	if bool(_skull.get("is_elevated")):
		return
	var platform: Node2D = _platform()
	_skull.set("mount_cooldown", 0.0)
	_skull.set("_transition_left", 0.0)
	_skull.set("global_position", platform.global_position + Vector2(0, 24))
	await physics_frame
	_check(bool(_skull.call("request_platform_toggle")) and bool(_skull.get("is_elevated")), "正式入口登台")
	_skull.set("_transition_left", 0.0)
	_skull.set("mount_cooldown", 0.0)

## 用正式下台入口回到地面。
func _dismount() -> void:
	if not bool(_skull.get("is_elevated")):
		return
	_skull.set("_transition_left", 0.0)
	_skull.set("mount_cooldown", 0.0)
	_check(bool(_skull.call("request_platform_toggle")) and not bool(_skull.get("is_elevated")), "正式入口下台")
	_skull.set("_transition_left", 0.0)
	_skull.set("mount_cooldown", 0.0)
	await physics_frame

## 每次受击前恢复固定生命/护盾，清掉无敌与隐匿。
func _prime(hp: float = 5.0, shield: float = 0.0) -> void:
	_skull.set("current_hp", hp)
	_skull.set("shield_cells", shield)
	_skull.set("is_invincible", false)
	_skull.set("invincible_time_left", 0.0)
	_skull.set("dodge_protection_left", 0.0)
	(_skull.get("status") as ActorStatus).break_stealth()
	_hp_events = 0
	_rolls = 0

## 掷 roll 后吃一发伤害，返回实际掉血量（护盾+生命）。
func _hit(roll: float, amount: float = 1.0, kind: StringName = &"direct", hp: float = 5.0, shield: float = 0.0) -> float:
	_prime(hp, shield)
	_roll = roll
	var before: float = float(_skull.get("current_hp")) + float(_skull.get("shield_cells"))
	_skull.call("take_damage", amount, kind)
	return before - float(_skull.get("current_hp")) - float(_skull.get("shield_cells"))

## 数据与候选资格。
func _data() -> void:
	_check(EffectCatalog.levels_of("sk_camouflage") == [1, 2, 3], "迷彩三级系列 sk_camouflage")
	_check(int(EffectCatalog.rarity("sk_camouflage", 1)) == 1 and int(EffectCatalog.rarity("sk_camouflage", 2)) == 2 and int(EffectCatalog.rarity("sk_camouflage", 3)) == 4, "稀有度 1 / 2 / 4")
	_check(is_equal_approx(EffectCatalog.stat("sk_camouflage", 1, "elevated_dodge_chance"), 0.3) and is_equal_approx(EffectCatalog.stat("sk_camouflage", 2, "elevated_dodge_chance"), 0.5) and is_equal_approx(EffectCatalog.stat("sk_camouflage", 3, "elevated_dodge_chance"), 0.75), "闪避率 30% / 50% / 75%")
	_check(EffectCatalog.stat("sk_camouflage", 2, "elevated_defense_penalty") == 0.0 and is_equal_approx(EffectCatalog.stat("sk_camouflage", 3, "elevated_defense_penalty"), 1.0) and is_equal_approx(EffectCatalog.stat("sk_camouflage", 3, "elevated_magic_resistance_penalty"), 1.0), "只有 III 带防御-1、法抗-1")
	var request: Dictionary = {"stage": "late", "chapter": 2, "pool_type": "build", "unlocked": {"w": false, "kingslayer": false, "skull": true}, "role_effects": {"skull": {}}}
	var ids: Array[String] = _ids(request)
	_check(ids.has("sk_camouflage_1") and ids.has("sk_camouflage_2") and not ids.has("sk_camouflage_3"), "I 不依赖伏击/骨斩；II 可直出；III 需逐级")
	request["role_effects"] = {"skull": {"sk_camouflage": 1}}
	_check(_ids(request).has("sk_camouflage_2"), "已有 I 可出 II")
	## 已有 II，开启高阶池与 Lv4，前三层仍不出 III
	for chapter: int in [1, 2, 3]:
		var high: Dictionary = {"stage": "final", "chapter": chapter, "pool_type": "high_build", "lv4_enabled": true, "unlocked": {"w": true, "kingslayer": true, "skull": true}, "role_effects": {"skull": {"sk_camouflage": 2}}}
		_check(not _ids(high).has("sk_camouflage_3"), "第%d层高阶池不出迷彩III" % chapter)
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		var leaked: bool = false
		for seed_value: int in range(40):
			rng.seed = seed_value
			high["guaranteed_rarity"] = 4
			high["size"] = 4
			var result: Dictionary = EffectPoolEngine.generate(high, rng)
			leaked = leaked or (result["effect_ids"] as Array).has("sk_camouflage_3")
		_check(not leaked, "第%d层带稀有度4保底也抽不到迷彩III" % chapter)
	var floor4: Dictionary = {"stage": "final", "chapter": 4, "pool_type": "high_build", "lv4_enabled": true, "unlocked": {"w": true, "kingslayer": true, "skull": true}, "role_effects": {"skull": {"sk_camouflage": 2}}}
	_check(_ids(floor4).has("sk_camouflage_3"), "第四层高阶池可以进入候选")

## 候选 effect_id。
func _ids(request: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for row: Variant in EffectPoolEngine.candidate_weights(request):
		result.append(str((row as Dictionary)["effect_id"]))
	return result

## 闪避概率边界、成功的副作用、不掷骰的情形、失败后的原流程。
func _dodge() -> void:
	_skull.set("camouflage_roll_source", Callable(self, "_next_roll"))
	await _mount()
	_check(_hit(0.0) > 0.0 and _rolls == 0, "未持有迷彩：高台照常受伤、不掷骰")
	_check(bool(_gs.call("grant_effect", "sk_camouflage_1")), "授予迷彩I")
	_check(_hit(0.29) == 0.0 and _rolls == 1, "迷彩I：roll 0.29 < 30% 闪避")
	_check(_hit(0.30) > 0.0 and _rolls == 1, "迷彩I：roll 等于 30% 判失败")
	## 成功：不扣血盾、不破隐匿、不报受伤事件、不新增无敌
	_prime(5.0, 1.0)
	_skull.call("apply_stealth", 5.0)
	_roll = 0.0
	_skull.call("take_damage", 1.0, &"direct")
	_check(is_equal_approx(float(_skull.get("current_hp")), 5.0) and is_equal_approx(float(_skull.get("shield_cells")), 1.0), "闪避成功：生命与护盾都不减少")
	_check(bool(_skull.call("is_stealthed")), "闪避成功：不解除隐匿")
	_check(_hp_events == 0 and not bool(_skull.get("is_invincible")), "闪避成功：无受伤事件、不额外进入受击无敌")
	_check(float(_skull.get("_camouflage_flash_left")) > 0.0, "闪避成功：有可见的半透明反馈")
	## 不掷骰：台上近战免疫、已无敌、倒地、0伤害
	_prime()
	_roll = 0.0
	_skull.call("take_damage", 3.0, &"melee")
	_check(_rolls == 0 and is_equal_approx(float(_skull.get("current_hp")), 5.0), "台上近战免疫优先，不掷骰")
	_prime()
	_skull.set("is_invincible", true)
	_skull.set("invincible_time_left", 1.0)
	_skull.call("take_damage", 1.0, &"direct")
	_check(_rolls == 0, "已无敌时不掷骰")
	_prime()
	_gs.set("explosion_resistance", 1)
	_skull.call("take_damage", 1.0, &"explosion")
	_check(_rolls == 0 and is_equal_approx(float(_skull.get("current_hp")), 5.0), "结算为0的攻击不掷骰、无闪避反馈")
	_gs.set("explosion_resistance", 0)
	## 地面不触发
	await _dismount()
	_check(_hit(0.0) > 0.0 and _rolls == 0, "地面不触发迷彩")
	await _mount()
	## 主控与 AI 一致
	_skull.set("is_controlled", true)
	_check(_hit(0.1) == 0.0, "主控碎骨同样闪避")
	_skull.set("is_controlled", false)
	_check(_hit(0.1) == 0.0, "AI 碎骨同样闪避")
	## II：50%
	_check(bool(_gs.call("grant_effect", "sk_camouflage_2")), "授予迷彩II")
	_check(_hit(0.49) == 0.0 and _hit(0.50) > 0.0, "迷彩II：0.49 闪避、0.50 失败")
	_check(is_equal_approx(float(_skull.call("get_defense")), 1.0), "I/II 不扣高台防御（基准1）")
	## 失败后原保护：护盾吸收 + 普通受击无敌；伏击III 抵消
	_check(is_equal_approx(_hit(0.9, 2.0, &"direct", 5.0, 1.0), 1.0) and is_equal_approx(float(_skull.get("shield_cells")), 0.0) and is_equal_approx(float(_skull.get("current_hp")), 5.0), "闪避失败：护盾照常吸收")
	_check(bool(_skull.get("is_invincible")), "闪避失败：普通受击无敌照常开启")
	for level: int in [1, 2, 3]:
		_gs.call("grant_effect", "sk_ambush_%d" % level)
	_prime()
	_skull.call("apply_stealth", 5.0)
	_roll = 0.9
	_skull.call("take_damage", 1.0, &"direct")
	_check(is_equal_approx(float(_skull.get("current_hp")), 5.0) and not bool(_skull.call("is_stealthed")) and _rolls == 1, "闪避失败后伏击III 仍抵消该击（只掷一次、不双重消费）")
	_prime()
	_skull.call("apply_stealth", 5.0)
	_roll = 0.0
	_skull.call("take_damage", 1.0, &"direct")
	_check(bool(_skull.call("is_stealthed")), "闪避成功时伏击III 的隐匿保留未被消费")

## III：75% 与只在高台生效的双抗代价。
func _cost() -> void:
	await _mount()
	_check(bool(_gs.call("grant_effect", "sk_camouflage_3")), "授予迷彩III")
	_check(_hit(0.74) == 0.0 and _hit(0.75) > 0.0, "迷彩III：0.74 闪避、0.75 失败")
	_check(is_equal_approx(float(_skull.call("get_defense")), 0.0), "III 高台基准防御 1 → 0")
	_check(is_equal_approx(_hit(0.99, 1.0, &"direct"), 1.0), "III 高台：攻击1按0防御结算为1")
	_check(is_equal_approx(float(_skull.call("get_magic_resistance")), -1.0) and is_equal_approx(_hit(0.99, 1.0, &"spell"), 1.0), "III 法抗0 → 有效0：法伤1仍为1，不额外增伤")
	await _dismount()
	_check(is_equal_approx(float(_skull.call("get_defense")), 1.0) and is_equal_approx(float(_skull.call("get_magic_resistance")), 0.0), "离台立即恢复地面防御1、法抗0")
	for cycle: int in range(3):
		await _mount()
		await _dismount()
	_check(is_equal_approx(float(_skull.call("get_defense")), 1.0), "反复上下台不累计扣属性")
	_check(bool(_gs.call("grant_effect", "sk_magic_resistance_1")) and bool(_gs.call("grant_effect", "sk_magic_resistance_2")), "授予法抗II（+1.5）")
	await _mount()
	_check(is_equal_approx(float(_skull.call("get_magic_resistance")), 0.5) and is_equal_approx(_hit(0.99, 1.0, &"spell"), 0.5), "III 高台法抗 1.5 → 0.5")
	_check(is_equal_approx(float(_skull.call("get_defense")), float(_gs.call("get_defense_bonus", "skull"))), "防御奖励与代价同时生效")
	## W 与弑君者没有迷彩收益或代价
	_check(float(_gs.call("get_role_series_stat", "w", "camouflage", "elevated_dodge_chance")) == 0.0 and float(_gs.call("get_role_series_stat", "kingslayer", "camouflage", "elevated_dodge_chance")) == 0.0, "W/弑君者读不到迷彩")
	_w.set("current_hp", 3.0)
	_w.set("shield_cells", 0.0)
	_w.set("is_invincible", false)
	_w.call("take_damage", 1.0, &"direct")
	_check(float(_w.get("current_hp")) < 3.0, "W 受伤不受迷彩影响")
	## Boss 高台斩杀：走 force_down，不经普通受伤，迷彩无法取消
	_prime(5.0, 1.0)
	_roll = 0.0
	_check(bool((load(PLATFORM_WATCH_PATH) as Script).call("execute_target", _skull)) and bool(_skull.get("is_downed")) and _rolls == 0, "Boss 高台斩杀必杀，不掷迷彩")

## 主流程。
func _run() -> void:
	_gs = root.get_node("GameState")
	_gs.call("reset_run")
	var packed: PackedScene = load("res://scene/skull_squad_test.tscn") as PackedScene
	_room = packed.instantiate()
	root.add_child(_room)
	current_scene = _room
	await process_frame
	await physics_frame
	_members = _room.get("members")
	for actor: Node in _members:
		if actor.get("role_id") == "skullshatterer":
			_skull = actor
		elif actor.get("role_id") == "w":
			_w = actor
	_check(_skull != null and _w != null and _platform() != null, "训练场有碎骨、W 与高台")
	if _skull == null or _w == null or _platform() == null:
		await _finish()
		return
	_freeze()
	_skull.connect("hp_changed", _on_hp_changed)
	_data()
	await _dodge()
	await _cost()
	await _finish()

## 清理并退出。
func _finish() -> void:
	if _gs != null:
		_gs.call("reset_run")
	if is_instance_valid(_room):
		_room.queue_free()
	await process_frame
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		channel.call("stop")
		channel.set("stream", null)
	await create_timer(0.2).timeout
	print("SKULL_CAMO checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)
