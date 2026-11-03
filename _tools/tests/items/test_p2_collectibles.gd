## ===== 资源池扩充 P2 藏品专项：C048–C054 数据/详情UI、属性链、敌弹、敌人减速、首击破防、医疗余量与自然援军追加 =====
## 运行: godot --headless --path . --script res://_tools/tests/items/test_p2_collectibles.gd
##
## 在第四层真实战斗房 chapter4_normal_1 中使用三名真实角色、真实敌人/弹体/援军队列与共享详情UI；
## 随机边界一律注入固定值。藏品通过 GameState.collectibles 授予，结束时 reset_run 清空，不读写正式存档。
extends SceneTree

const MEDKIT_PATH: String = "res://resources/pickups/pickup_medkit.tres" ## 真实医疗包（1生命、2秒）
const ROOM_PATH: String = "res://scene/chapter4/chapter4_normal_1.tscn" ## 第四层真实战斗房
const FLAVORS: Dictionary = {
	"C048": "送信人没有回来，信却退回来了。",
	"C049": "禁止通行。禁令背面，刻着另一条出城的路。",
	"C050": "锁已经断了，手腕上的痕迹还在。",
	"C051": "没有印章。约定的地方，仍有人赶来。",
	"C052": "名单上没有健康的人，只有暂时还能照顾别人的人。",
	"C053": "它保护过谁，又被谁穿着举起盾牌？",
	"C054": "雇主只付一次钱，佣兵得让它多撑几场。",
} ## 交接文档给定的背景原文
const RARITIES: Dictionary = {"C048": "普通", "C049": "普通", "C050": "普通", "C051": "稀有", "C052": "稀有", "C053": "特殊", "C054": "特殊"} ## 稀有度
const REGIONS: Dictionary = {"C048": Vector2(0, 0), "C049": Vector2(64, 0), "C050": Vector2(128, 0), "C051": Vector2(192, 0), "C052": Vector2(0, 64), "C053": Vector2(64, 64), "C054": Vector2(128, 64)} ## 行优先图集格

var _checks: int = 0
var _failures: int = 0
var _gs: Node = null
var _room: Node2D = null
var _battle: Node = null
var _members: Array = []
var _w: Node2D = null
var _ks: Node2D = null
var _skull: Node2D = null
var _rewards: Script = null ## 运行时 load，避免预编译期引用 autoload
var _roll_value: float = 0.0 ## 注入给 C051 的固定 roll
var _roll_calls: int = 0 ## C051 实际掷骰次数
var _pick_value: int = 0 ## 注入给 C051 的选队索引

## autoload 就绪后运行。
func _initialize() -> void:
	call_deferred("_run")

## 断言计数；失败用 push_error 让执行器识别。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("P2_COLLECTIBLES_FAIL: " + label)

## 只持有给定藏品。
func _own(ids: Array) -> void:
	var owned: Dictionary = {}
	for id: Variant in ids:
		owned[str(id)] = 1
	_gs.set("collectibles", owned)

## 注入的 C051 掷骰：返回固定值并计数。
func _next_roll() -> float:
	_roll_calls += 1
	return _roll_value

## 注入的 C051 选队索引。
func _next_pick(_size: int) -> int:
	return _pick_value

## 载入真实第四层房间并冻结自动帧；角色与援军队列保持真实对象。
func _enter() -> void:
	_check(change_scene_to_file(ROOM_PATH) == OK, "载入第四层真实战斗房")
	await scene_changed
	_room = current_scene as Node2D
	_battle = _room.get_node_or_null("WaveSpawner")
	_battle.set_process(false)
	for frame: int in range(12):
		await physics_frame
	var manager: Node = _room.get_node_or_null("MainlineSquad")
	manager.set("cinematic", false)
	_room.get_node("UI").set("level_intro_playing", false)
	_room.process_mode = Node.PROCESS_MODE_DISABLED
	_members = manager.get("members")
	for actor: Node in _members:
		var role: String = str(_gs.call("role_of", actor))
		if role == "w":
			_w = actor as Node2D
		elif role == "kingslayer":
			_ks = actor as Node2D
		elif role == "skull":
			_skull = actor as Node2D
	_battle.set("enabled", true)

## 七条数据、背景、图标格序与投放资格。
func _data() -> void:
	_own([])
	var unlocks: Script = load("res://scene/systems/permanent_unlocks.gd") as Script
	for id: String in FLAVORS:
		var row: Dictionary = CollectibleCatalog.row(id)
		_check(not row.is_empty() and bool(row.get("enabled", false)) and bool(row.get("unique", false)), "%s 启用且同局唯一" % id)
		_check(str(row.get("acquisition_pool", "")) == "general" and str(row.get("rarity", "")) == str(RARITIES[id]), "%s 通用池、稀有度%s" % [id, RARITIES[id]])
		_check(int(row.get("min_chapter", 0)) == (4 if id == "C051" else 0), "%s 章节门槛只有 C051=4" % id)
		_check(CollectibleCatalog.flavor_text(id) == str(FLAVORS[id]) and str(_rewards.call("collectible_flavor", id)) == str(FLAVORS[id]), "%s 背景小字为独立字段原文" % id)
		_check(not str(_rewards.call("collectible_description", id)).contains(str(FLAVORS[id])), "%s 规则正文不拼接背景" % id)
		var path: String = "res://resources/texture/collectibles/%s.tres" % id.to_lower()
		_check(str(row.get("icon_path", "")) == path, "%s 图标指向自身 AtlasTexture" % id)
		var icon: AtlasTexture = load(path) as AtlasTexture
		_check(icon != null and icon.atlas != null and icon.atlas.resource_path == "res://resources/texture/collectibles/p2_collectible_icons.png", "%s 使用P2独立图集" % id)
		_check(icon != null and icon.region == Rect2(REGIONS[id] as Vector2, Vector2(64, 64)), "%s 行优先格序正确" % id)
		_check(bool(unlocks.call("collectible_available", id)), "%s 不被永久解锁意外锁定" % id)
	_check(CollectibleCatalog.flavor_text("C005").is_empty() and CollectibleCatalog.flavor_text("C046").is_empty(), "旧藏品无背景字段时为空")
	## 楼层与来源资格按最高危机等级校验，危机门槛另见 test_permanent_unlocks。
	_gs.set("crisis_level", CrisisLevel.max_level())
	var early: Array[String] = _row_ids(CollectibleCatalog.reward_rows("general", 3))
	var floor4: Array[String] = _row_ids(CollectibleCatalog.reward_rows("general", 4))
	var shop4: Array[String] = _row_ids(CollectibleCatalog.reward_rows("shop", 4))
	_gs.set("crisis_level", CrisisLevel.default_level())
	for id: String in FLAVORS:
		_check(floor4.has(id) and shop4.has(id), "%s 第四层通用池与商店均可出现" % id)
		_check(early.has(id) == (id != "C051"), "%s 前三层资格（仅C051排除）" % id)
	_own(["C048", "C051"])
	floor4 = _row_ids(CollectibleCatalog.reward_rows("general", 4))
	_check(not floor4.has("C048") and not floor4.has("C051") and floor4.has("C049"), "已持有的P2藏品不再投放")
	_own([])

## 抽取结果的 collectible_id 列表。
func _row_ids(rows: Array[Dictionary]) -> Array[String]:
	var result: Array[String] = []
	for row: Dictionary in rows:
		result.append(str(row["collectible_id"]))
	return result

## 共享详情：14px 正文 + 8px 间距 + 12px 灰色背景；角色效果与旧藏品不占位；真实B面板与搜刮入口。
func _detail_ui() -> void:
	var host: Control = Control.new()
	host.size = Vector2(640, 360)
	root.add_child(host)
	var target: Button = Button.new()
	target.position = Vector2(600, 330)
	target.size = Vector2(32, 24)
	host.add_child(target)
	await process_frame
	var details: Script = load("res://scene/ui/reward_detail_ui.gd") as Script
	details.call("_show", host, target, "感染者互助名册", str(CollectibleCatalog.row("C052")["description"]), Color("b890ef"), FLAVORS["C052"])
	for frame: int in range(3):
		await process_frame
	var popup: PanelContainer = host.get_node("RewardDetailLayer/RewardDetails") as PanelContainer
	var body: VBoxContainer = host.get_node("RewardDetailLayer/RewardDetails/Body") as VBoxContainer
	var text: RichTextLabel = host.get_node("RewardDetailLayer/RewardDetails/Body/Text") as RichTextLabel
	var flavor: Label = host.get_node("RewardDetailLayer/RewardDetails/Body/Flavor") as Label
	_check(flavor.visible and flavor.text == str(FLAVORS["C052"]), "藏品详情显示背景小字")
	_check(text.get_theme_font_size("normal_font_size") == 22 and flavor.get_theme_font_size("font_size") == 13, "规则22px、背景13px（与暂停菜单字号统一）")
	_check(body.get_theme_constant("separation") == 8 and absf(flavor.position.y - (text.position.y + text.size.y) - 8.0) < 0.6, "正文与背景真实间距8px")
	var gray: Color = flavor.get_theme_color("font_color")
	_check(absf(gray.r - gray.g) < 0.06 and absf(gray.g - gray.b) < 0.06 and gray.v < 0.75, "背景为灰色")
	_check(not text.get_parsed_text().contains(str(FLAVORS["C052"])) and text.get_parsed_text().contains(str(CollectibleCatalog.row("C052")["description"])), "规则正文与背景分离")
	var bounds: Rect2 = host.get_viewport_rect()
	_check(popup.global_position.x >= 7.9 and popup.global_position.y >= 7.9 and popup.global_position.x + popup.size.x <= bounds.end.x - 7.9 and popup.global_position.y + popup.size.y <= bounds.end.y - 7.9, "右下角条目的详情翻转并贴边收在画布内")
	details.call("_show", host, target, "W·惊喜I", EffectCatalog.description_of("w_surprise", 1), Color("79d591"))
	await process_frame
	_check(not flavor.visible and flavor.text.is_empty(), "角色效果详情无背景、不留空白占位")
	details.call("_show", host, target, "旧藏品", str(CollectibleCatalog.row("C005")["description"]), Color("b890ef"), CollectibleCatalog.flavor_text("C005"))
	await process_frame
	_check(not flavor.visible, "旧藏品无背景字段时不占位")
	details.call("_show", host, target, "转义", "规则", Color("b890ef"), "[b]原样[/b]")
	await process_frame
	_check(flavor.text == "[b]原样[/b]" and flavor is Label, "背景是纯文本控件，BBCode 原样显示不解析")
	host.queue_free()
	## 真实B面板：藏品条目传入背景，键盘焦点同样显示。
	_own(["C048", "C005"])
	var panel: Node = root.get_node("CharacterPanel")
	panel.call("_open")
	await process_frame
	var panel_body: Control = panel.get("_panel") as Control
	var grid: GridContainer = panel.get("_collectibles_grid") as GridContainer
	var seen: int = 0
	for child: Node in grid.get_children():
		if not child is Button:
			continue
		var button: Button = child as Button
		var id: String = str(button.get_meta("collectible_id", ""))
		panel.call("_open")
		button.focus_entered.emit()
		var panel_flavor: Label = panel_body.get_node_or_null("RewardDetailLayer/RewardDetails/Body/Flavor") as Label
		if id == "C048":
			seen += 1
			_check(panel_flavor != null and panel_flavor.visible and panel_flavor.text == str(FLAVORS["C048"]), "真实B面板 C048 详情显示背景")
		elif id == "C005":
			seen += 1
			_check(panel_flavor != null and not panel_flavor.visible, "真实B面板旧藏品不显示背景")
	_check(seen == 2, "B面板两件藏品均检查")
	panel.call("_close")
	## 真实搜刮入口。
	var loot_ui: Node = _room.get("loot_ui")
	var key: String = "p2_detail_probe"
	(_gs.get("chapter4_loot") as Dictionary)[key] = {"items": [{"id": "p2_item", "kind": "collectible", "collectible_id": "C053", "claimed": false, "abandoned": false}]}
	loot_ui.set("room_key", key)
	loot_ui.call("show_loot")
	await process_frame
	var overlay: Control = loot_ui.get("_overlay") as Control
	var loot_button: Button = overlay.find_child("p2_item", true, false) as Button
	_check(loot_button != null and loot_button.icon != null, "搜刮条目带 C053 图标")
	if loot_button != null:
		loot_button.focus_entered.emit()
		await process_frame
		var loot_flavor: Label = overlay.get_node_or_null("RewardDetailLayer/RewardDetails/Body/Flavor") as Label
		_check(loot_flavor != null and loot_flavor.visible and loot_flavor.text == str(FLAVORS["C053"]), "真实搜刮详情显示背景")
	loot_ui.call("close_loot")
	(_gs.get("chapter4_loot") as Dictionary).erase(key)
	_own([])

## C053/C054：防御沿现有访问链，允许负防御；正常移速独立×0.85；技能充能减时与 C012 相加，不改上下台冷却。
func _stats() -> void:
	_own([])
	_skull.set("is_elevated", false)
	var base: Dictionary = {"w": float(_w.call("get_defense")), "ks": float(_ks.call("get_defense")), "skull": float(_skull.call("get_defense"))}
	_check(is_equal_approx(float(base["w"]), 0.0) and is_equal_approx(float(base["ks"]), 0.0) and is_equal_approx(float(base["skull"]), 1.0), "基线防御 W0 / 弑君者0 / 碎骨地面1")
	_own(["C054"])
	_check(is_equal_approx(float(_w.call("get_defense")), -0.5) and is_equal_approx(float(_ks.call("get_defense")), -0.5), "C054 无防御的 W/弑君者实际 -0.5（不被下限吞掉）")
	_check(is_equal_approx(float(_skull.call("get_defense")), 0.5), "C054 碎骨地面 1 → 0.5")
	_skull.set("is_elevated", true)
	_check(is_equal_approx(float(_skull.call("get_defense")), 0.5), "C054 碎骨高台 1 → 0.5")
	_own(["C053"])
	_check(is_equal_approx(float(_skull.call("get_defense")), 2.0), "C053 碎骨高台 1 → 2")
	_skull.set("is_elevated", false)
	_check(is_equal_approx(float(_w.call("get_defense")), 1.0) and is_equal_approx(float(_ks.call("get_defense")), 1.0) and is_equal_approx(float(_skull.call("get_defense")), 2.0), "C053 三人防御 +1")
	_own(["C053", "C054"])
	_check(is_equal_approx(float(_w.call("get_defense")), 0.5) and is_equal_approx(float(_ks.call("get_defense")), 0.5) and is_equal_approx(float(_skull.call("get_defense")), 1.5), "C053+C054 净 +0.5")
	_own(["C053", "C054", "C027"])
	var controlled: String = str(_gs.get("squad_controlled_role"))
	for actor: Node2D in [_w, _ks]:
		var role: String = str(_gs.call("role_of", actor))
		_check(is_equal_approx(float(actor.call("get_defense")), 0.5 if role == controlled else 0.0), "C027 非主控在 C053/C054 之后再扣 0.5：" + role)
	var panel: Node = root.get_node("CharacterPanel")
	_own(["C054"])
	_check(is_equal_approx(float(_gs.call("collectible_defense_penalty", "w")), 0.5) and is_equal_approx(float(_gs.call("get_defense_bonus", "w")), 0.0), "面板读取同一访问链：正加成0、负代价0.5")
	## 正常移速
	_own([])
	var speeds: Array[float] = []
	for actor: Node2D in [_w, _ks, _skull]:
		speeds.append(float(actor.call("_get_effective_move_spped")))
	_own(["C053"])
	for index: int in range(3):
		var actor: Node2D = [_w, _ks, _skull][index]
		_check(is_equal_approx(float(actor.call("_get_effective_move_spped")), speeds[index] * 0.85), "C053 正常移速 ×0.85：" + str(_gs.call("role_of", actor)))
	_own(["C053", "C010"])
	_check(is_equal_approx(float(_w.call("_get_effective_move_spped")), speeds[0] * 1.1 * 0.85), "已有 +10% 时先加速再独立 ×0.85（不是简单 -15%）")
	_own(["C053"])
	var ks_home: Vector2 = _ks.global_position
	_ks.global_position = Vector2(3000, 3000)
	_ks.set("dodge_charges", 2)
	_ks.set("current_hp", float(_ks.call("get_max_health")))
	_check(bool(_ks.call("request_dodge", Vector2.RIGHT)), "持有C053时弑君者可正常翻滚")
	_ks.process_mode = Node.PROCESS_MODE_ALWAYS
	_ks.call("_physics_process", 1.0 / 60.0)
	_check(is_equal_approx((_ks.get("velocity") as Vector2).length(), 48.0 / float(_ks.get("_dodge_duration"))), "翻滚固定位移速度不乘0.85")
	_ks.process_mode = Node.PROCESS_MODE_INHERIT
	_ks.set("dodge_time_left", 0.0)
	_ks.global_position = ks_home
	## 技能充能
	_own([])
	var bomb: float = float(_w.call("_bomb_recharge_duration"))
	var dodge: float = float(_ks.call("get_dodge_recharge_duration"))
	var grenade: float = float(_skull.call("_grenade_recharge_interval"))
	var platform_cd: float = float(_skull.call("platform_cooldown"))
	var fire: Array[float] = []
	for actor: Node2D in [_w, _ks, _skull]:
		fire.append(float(actor.call("_get_effective_fire_interval")))
	_own(["C054"])
	_check(is_equal_approx(float(_w.call("_bomb_recharge_duration")), bomb * 0.8) and is_equal_approx(float(_ks.call("get_dodge_recharge_duration")), dodge * 0.8) and is_equal_approx(float(_skull.call("_grenade_recharge_interval")), grenade * 0.8), "C054 三人技能充能时间 ×0.8")
	_own(["C054", "C012"])
	_check(is_equal_approx(float(_gs.call("skill_cooldown_multiplier", "w")), 0.7) and is_equal_approx(float(_skull.call("_grenade_recharge_interval")), grenade * 0.7), "C012 10% + C054 20% 相加为 30%，不另乘")
	_check(is_equal_approx(float(_skull.call("platform_cooldown")), platform_cd * 0.9), "上下台冷却只保留 C012 既有口径，C054 不缩短")
	for index: int in range(3):
		_check(is_equal_approx(float([_w, _ks, _skull][index].call("_get_effective_fire_interval")), fire[index]), "C054 不改普攻间隔")
	_skull.set("grenade_charges", 0)
	_skull.set("grenade_recharge", 1.0)
	_own(["C054"])
	_check(int(_skull.get("grenade_charges")) == 0 and is_equal_approx(float(_skull.get("grenade_recharge")), 1.0), "获得时不免费补格、不重置进度")
	_check(is_equal_approx(float(panel.call("_recharge_seconds", "skull")), float(_skull.call("_grenade_recharge_interval"))), "B面板显示实际充能秒数")
	_skull.set("grenade_charges", int(_gs.call("get_skill_capacity", "skull")))
	_own([])

## 在远离墙体的位置生成真实弹体（逐帧手动推进）。
func _spawn_bullet(path: String, from_script: bool = false) -> Node2D:
	var bullet: Node2D = null
	if from_script:
		bullet = (load(path) as Script).new() as Node2D
	else:
		bullet = (load(path) as PackedScene).instantiate() as Node2D
	_room.add_child(bullet)
	bullet.global_position = Vector2(6000, 6000)
	bullet.process_mode = Node.PROCESS_MODE_DISABLED
	return bullet

## 逐帧推进直到弹体自行结束，返回飞行距离与耗时。
func _fly(bullet: Node2D, step: float = 1.0 / 60.0) -> Vector2:
	var start: Vector2 = bullet.global_position
	var elapsed: float = 0.0
	var last: Vector2 = start
	for frame: int in range(2000):
		if bullet.is_queued_for_deletion():
			break
		bullet.call("_physics_process", step)
		elapsed += step
		if not bullet.is_queued_for_deletion():
			last = bullet.global_position
		else:
			last = bullet.global_position
	return Vector2(start.distance_to(last), elapsed)

## C048：敌方实体弹 ×0.85 速度、÷0.85 寿命、射程不变；反射恢复原速、回弹只施加一次；创建快照；友弹/落点轰炸不变。
func _bullets() -> void:
	_own([])
	var plain: Node2D = _spawn_bullet("res://scene/ranged_bullet.tscn")
	plain.call("setup", Vector2.RIGHT, 1.0)
	var plain_flight: Vector2 = _fly(plain)
	_own(["C048"])
	var slow: Node2D = _spawn_bullet("res://scene/ranged_bullet.tscn")
	slow.call("setup", Vector2.RIGHT, 1.0)
	slow.call("_physics_process", 0.0)
	_check(is_equal_approx(float(slow.get("speed")), 60.0 * 0.85) and is_equal_approx(float(slow.get("_life")), 1.25 / 0.85), "RangedBullet 速度 60→51、寿命 1.25→1.47")
	var slow_flight: Vector2 = _fly(slow)
	_check(absf(slow_flight.x - plain_flight.x) <= 1.0 and slow_flight.y > plain_flight.y + 0.15, "无障碍最终射程相同（%.2f vs %.2f），飞行时间更长" % [slow_flight.x, plain_flight.x])
	## 反射/回弹/再反射：无倍率漂移，寿命重置沿用原规则
	var pong: Node2D = _spawn_bullet("res://scene/ranged_bullet.tscn")
	pong.call("setup", Vector2.RIGHT, 1.0)
	pong.call("_physics_process", 1.0 / 60.0)
	for cycle: int in range(3):
		pong.call("reflect_back", _ks, 1.0, false)
		_check(is_equal_approx(float(pong.get("speed")), 60.0) and is_equal_approx(float(pong.get("_life")), 1.25) and bool(pong.get("reflected")), "反射转友方恢复原速、寿命按原规则重置（第%d轮）" % cycle)
		pong.call("return_to_player", Vector2(6100, 6000))
		_check(is_equal_approx(float(pong.get("speed")), 51.0) and is_equal_approx(float(pong.get("_life")), 1.25 / 0.85) and not bool(pong.get("reflected")), "回弹转敌对只施加一次倍率（第%d轮）" % cycle)
	_check(pong.get("reflect_source") == _ks, "反射归因保留")
	pong.queue_free()
	## 快照：获得前创建的弹不变，失去后已创建的仍按创建时
	_own([])
	var before_gain: Node2D = _spawn_bullet("res://scene/ranged_bullet.tscn")
	before_gain.call("_physics_process", 0.0)
	_own(["C048"])
	before_gain.call("_physics_process", 1.0 / 60.0)
	var after_gain: Node2D = _spawn_bullet("res://scene/ranged_bullet.tscn")
	after_gain.call("_physics_process", 0.0)
	_own([])
	after_gain.call("_physics_process", 1.0 / 60.0)
	_check(is_equal_approx(float(before_gain.get("speed")), 60.0) and is_equal_approx(float(after_gain.get("speed")), 51.0), "按创建时持有状态快照，之后获得/失去不改已飞行弹")
	for frame: int in range(5):
		after_gain.call("_physics_process", 1.0 / 60.0)
	_check(is_equal_approx(float(after_gain.get("speed")), 51.0), "逐帧不重复乘 0.85")
	before_gain.queue_free()
	after_gain.queue_free()
	## Boss 弹
	_own(["C048"])
	var boss_bullet: Node2D = _spawn_bullet("res://scene/boss_bullet.tscn")
	boss_bullet.call("setup", Vector2.RIGHT, 1.0)
	boss_bullet.call("_physics_process", 0.0)
	_check(is_equal_approx(float(boss_bullet.get("speed")), 85.0 * 0.85) and is_equal_approx(float(boss_bullet.get("_life")), 3.0 / 0.85), "BossBullet 速度×0.85、寿命÷0.85")
	boss_bullet.queue_free()
	## 第四章实体弹：按 attacker_team 区分
	var hostile: Node2D = _spawn_bullet("res://scene/chapter4/chapter4_projectile.gd", true)
	hostile.set("attacker_team", "enemy")
	hostile.set("speed", 115.0)
	hostile.set("max_lifetime", 2.8)
	hostile.set("_life", 2.8)
	hostile.call("setup", Vector2.RIGHT, 1.0)
	hostile.call("_physics_process", 0.0)
	var support: Node2D = _spawn_bullet("res://scene/chapter4/chapter4_projectile.gd", true)
	support.set("attacker_team", "support")
	support.set("speed", 115.0)
	support.set("max_lifetime", 2.8)
	support.set("_life", 2.8)
	support.call("setup", Vector2.RIGHT, 1.0)
	support.call("_physics_process", 0.0)
	_check(is_equal_approx(float(hostile.get("speed")), 115.0 * 0.85) and is_equal_approx(float(hostile.get("_life")), 2.8 / 0.85), "第四章敌方实体弹减速且延寿")
	_check(is_equal_approx(float(support.get("speed")), 115.0) and is_equal_approx(float(support.get("_life")), 2.8), "第四章友方援军弹不受影响（虽然同样只打玩家层碰撞位）")
	hostile.call("reflect_back", _ks, 1.0, false)
	_check(is_equal_approx(float(hostile.get("speed")), 115.0) and str(hostile.get("attacker_team")) == "enemy", "第四章弹反射恢复原速，发射阵营快照保留")
	hostile.queue_free()
	support.queue_free()
	## 落点轰炸与我方弹不是 C048 对象
	var shell: Node2D = (load("res://scene/chapter4/chapter4_shell.gd") as Script).new() as Node2D
	_check(not shell.has_method("_ensure_flight_baseline"), "第四章落点炮弹（预警计时）不改")
	shell.free()
	var own_bullet: Node2D = (load("res://scene/bullet.tscn") as PackedScene).instantiate() as Node2D
	_check(not own_bullet.has_method("_ensure_flight_baseline"), "我方子弹不改")
	own_bullet.free()
	_own([])

## 生成一个冻结的真实敌人。
func _spawn_enemy(key: String, position: Vector2) -> Node2D:
	var paths: Script = load("res://scene/combat/enemy_paths.gd") as Script
	var enemy: Node2D = (load(str(paths.call("scene_path", key))) as PackedScene).instantiate() as Node2D
	_room.add_child(enemy)
	enemy.global_position = position
	enemy.process_mode = Node.PROCESS_MODE_DISABLED
	return enemy

## C049：普通0.90/精英0.95/Boss与友方1.0；与临时减速取更强者；编队中心同步。
func _enemy_slow() -> void:
	_own([])
	var basic: Node2D = _spawn_enemy("enemy_basic", Vector2(5000, 5000))
	var speed: float = float(basic.call("_get_speed"))
	var nominal: float = float(basic.call("_nominal_speed"))
	_own(["C049"])
	_check(is_equal_approx(float(basic.call("_get_speed")), speed * 0.9), "普通敌人正常移速 ×0.90")
	_check(is_equal_approx(float(basic.call("_nominal_speed")), nominal) and is_equal_approx(float(basic.get("external_slow_multiplier")), 1.0), "不改名义速度、不写临时减速字段（冲锋等仍读原字段）")
	basic.call("apply_external_slow", 0.6, 1.0)
	_check(is_equal_approx(float(basic.call("_get_speed")), speed * 0.6), "已有 0.60 减速时仍为 0.60（取更强者，不变 0.54）")
	basic.call("_update_external_slow", 1.5)
	_check(is_equal_approx(float(basic.call("_get_speed")), speed * 0.9), "临时减速到期回到 0.90")
	_own(["C049", "C049"])
	_check(is_equal_approx(float(basic.call("_get_speed")), speed * 0.9), "重复获得不累计")
	basic.set("is_elite", true)
	_check(is_equal_approx(float(basic.call("_get_speed")), speed * 0.95), "精英（显式 is_elite）×0.95")
	basic.set("is_elite", false)
	var boss_config: Resource = (basic.get("config") as Resource).duplicate()
	boss_config.set("enemy_type", 4)
	basic.set("config", boss_config)
	_check(is_equal_approx(float(basic.call("collectible_move_slow_multiplier")), 1.0), "Boss 类型不受影响")
	basic.queue_free()
	## 第四章：敌方普通/精英混编、友方 support
	_own([])
	var unit: Node = _battle.call("_spawn_unit", "weak_squad_rhodes3", "enemy", Vector2(5200, 5200), "", "", ["rhodes_melee", "police_melee_elite"])
	var ally_unit: Node = _battle.call("_spawn_unit", "support_compatriots", "support", Vector2(5400, 5400), "", "", ["rhodes_melee"])
	unit.process_mode = Node.PROCESS_MODE_DISABLED
	ally_unit.process_mode = Node.PROCESS_MODE_DISABLED
	var march: float = float(unit.get("_march_speed"))
	_check(is_equal_approx(float(unit.call("_effective_march_speed")), march), "未持有时编队中心沿用原最慢速度")
	_own(["C049"])
	var slowest: float = INF
	for member: Node in unit.get("members"):
		var factor: float = 0.95 if bool(member.get("is_elite")) else 0.9
		_check(is_equal_approx(float(member.call("collectible_move_slow_multiplier")), factor), "第四章成员按显式精英元数据取档")
		slowest = minf(slowest, float((member.get("config") as Resource).get("move_speed")) * factor)
	_check(is_equal_approx(float(unit.call("_effective_march_speed")), minf(march, slowest)), "编队中心=最慢存活成员的有效正常速度（%.2f）" % slowest)
	var ally_member: Node = (ally_unit.get("members") as Array)[0]
	_check(is_equal_approx(float(ally_member.call("collectible_move_slow_multiplier")), 1.0) and is_equal_approx(float(ally_unit.call("_effective_march_speed")), float(ally_unit.get("_march_speed"))), "友方 support 单位与编队不受影响")
	unit.queue_free()
	ally_unit.queue_free()
	_own([])

## 让弑君者近战一次（禁用暴击掷骰的随机性）。
func _ks_hit(enemy: Node2D) -> void:
	_ks.set("next_attack_crit_bonus", -10.0)
	_ks.call("_attack_enemy", enemy)

## C050：伤害先按未破防结算再施加1级；已破防不加层不续时；拒绝/致死不施加；枪弹不触发。
func _melee() -> void:
	_gs.set("role_effect_levels", {})
	_own([])
	var target: Node2D = _spawn_enemy("enemy_basic", Vector2(5000, 5100))
	target.set("is_elite", true)
	target.set("max_hp", 100)
	target.set("current_hp", 100.0)
	_ks_hit(target)
	_check(not bool(target.call("has_defense_break")), "未持有：普通近战不破防")
	target.set("current_hp", 100.0)
	_own(["C050"])
	var attack: float = float(_ks.call("get_attack_damage"))
	_ks_hit(target)
	var first: float = 100.0 - float(target.get("current_hp"))
	_check(is_equal_approx(first, maxf(0.5, attack - 1.0)), "首刀按未破防防御1结算（%.2f）" % first)
	_check(int(target.call("defense_break_level")) == 1, "首刀后施加1级破防")
	var status: Object = target.get("status")
	status.set("break_time_left", 1.0)
	target.set("current_hp", 100.0)
	_ks_hit(target)
	var second: float = 100.0 - float(target.get("current_hp"))
	_check(is_equal_approx(second, maxf(0.5, attack)) and int(target.call("defense_break_level")) == 1 and is_equal_approx(float(status.get("break_time_left")), 1.0), "第二刀按破防伤害、不加层不续时")
	status.call("clear_break")
	_ks_hit(target)
	_check(int(target.call("defense_break_level")) == 1, "破防结束后再次未破防命中可重新施加")
	## 被拒绝的命中：友方援军拒收队伍伤害
	var ally_unit: Node = _battle.call("_spawn_unit", "support_compatriots", "support", Vector2(5300, 5300), "", "", ["rhodes_melee"])
	ally_unit.process_mode = Node.PROCESS_MODE_DISABLED
	var ally: Node2D = (ally_unit.get("members") as Array)[0] as Node2D
	_ks_hit(ally)
	_check(not bool(ally.call("has_defense_break")), "目标拒绝伤害（无受理回执）不施加")
	ally_unit.queue_free()
	## 当刀死亡
	var fragile: Node2D = _spawn_enemy("enemy_basic", Vector2(5000, 5200))
	fragile.set("current_hp", 0.5)
	_ks_hit(fragile)
	_check(bool(fragile.get("is_dead")) and not bool(fragile.call("has_defense_break")), "敌人当刀死亡不施加")
	## 枪弹/派生伤害
	var shot: Node2D = _spawn_enemy("enemy_basic", Vector2(5000, 5300))
	shot.set("current_hp", 50.0)
	shot.call("_take_damage", 1.0, _w, &"projectile")
	shot.call("_take_damage", 1.0, _ks, &"direct")
	_check(not bool(shot.call("has_defense_break")), "W 子弹与非近战入口的队伍伤害不触发")
	## 碎骨刺刀：物理、法伤变体与骨斩合并
	var bayonet: Node2D = _spawn_enemy("enemy_basic", Vector2(5000, 5400))
	bayonet.set("current_hp", 50.0)
	_skull.call("_attack_enemy", bayonet)
	_check(int(bayonet.call("defense_break_level")) == 1, "碎骨物理刺刀施加1级")
	var spell_target: Node2D = _spawn_enemy("enemy_basic", Vector2(5000, 5500))
	spell_target.set("current_hp", 50.0)
	_gs.call("grant_effect", "sk_burning_blade_1")
	_skull.call("_attack_enemy", spell_target)
	_check(int(spell_target.call("defense_break_level")) == 1, "碎骨灼刃法伤刺刀同样施加")
	_gs.call("grant_effect", "sk_bone_slash_1")
	var bone: Node2D = _spawn_enemy("enemy_basic", Vector2(5000, 5600))
	bone.set("current_hp", 50.0)
	_skull.call("_attack_enemy", bone)
	_check(int(bone.call("defense_break_level")) == 1 and is_equal_approx(float((bone.get("status") as Object).get("break_time_left")), 3.0), "骨斩与C050同刀只产生一次1级状态，不叠成2级")
	(bone.get("status") as Object).set("break_time_left", 1.0)
	_skull.call("_attack_enemy", bone)
	_check(int(bone.call("defense_break_level")) == 1, "已破防时C050不降级不叠层（骨斩按原规则刷新）")
	for enemy: Node2D in [target, fragile, shot, bayonet, spell_target, bone]:
		if is_instance_valid(enemy):
			enemy.queue_free()
	_gs.set("role_effect_levels", {})
	_own([])

## 医疗测试前把三人放在固定位置并设定缺口。
func _medkit_layout(w_missing: float, ks_missing: float, skull_missing: float, skull_offset: float = 64.0) -> void:
	var origin: Vector2 = Vector2(4000, 4000)
	_w.global_position = origin
	_ks.global_position = origin + Vector2(32, 0)
	_skull.global_position = origin + Vector2(skull_offset, 0)
	var missing: Array[float] = [w_missing, ks_missing, skull_missing]
	var actors: Array[Node2D] = [_w, _ks, _skull]
	for index: int in range(3):
		var actor: Node2D = actors[index]
		actor.set("is_downed", false)
		actor.set("_regen_pending", 0.0)
		actor.set("_regen_time_left", 0.0)
		actor.set("_regen_transferable", false)
		actor.set("last_medkit_transfer", {})
		actor.set("current_hp", float(actor.call("get_max_health")) - missing[index])

## 推进某名角色的医疗计时并等到帧末余量结算。
func _advance_regen(actor: Node2D, seconds: float) -> void:
	actor.call("_update_pickup_effects", seconds)
	await process_frame

## 每人的缺口。
func _missing(actor: Node2D) -> float:
	return float(actor.call("get_max_health")) - float(actor.get("current_hp"))

## C052：2秒延迟与max合并保留；主包自疗后余量转96px内缺血最多者；预算守恒；广域合法共享保留。
func _medkit() -> void:
	var medkit: Resource = load(MEDKIT_PATH)
	_check(float(medkit.get("heal_amount")) == 1.0 and float(medkit.get("duration")) == 2.0, "真实医疗包 1生命/2秒")
	_gs.set("role_effect_levels", {})
	_own([])
	## 无C052：原规则
	_medkit_layout(0.5, 1.0, 1.5)
	_check(bool(_w.call("apply_pickup", medkit)), "W 拾取医疗包")
	await _advance_regen(_w, 1.9)
	_check(is_equal_approx(_missing(_w), 0.5), "0–2秒内不回血")
	await _advance_regen(_w, 0.11)
	_check(is_equal_approx(_missing(_w), 0.0) and is_equal_approx(_missing(_ks), 1.0) and is_equal_approx(_missing(_skull), 1.5), "无C052：到期自疗0.5，余量作废，队友不变")
	_medkit_layout(0.0, 1.0, 0.0)
	_check(bool(_w.call("apply_pickup", medkit)), "无C052：满血拾取保持原规则（照常领取）")
	## 持有C052
	_own(["C052"])
	_medkit_layout(0.5, 1.0, 1.5)
	_check(bool(_w.call("apply_pickup", medkit)), "C052：自身缺血可领取")
	await _advance_regen(_w, 1.98)
	_check(is_equal_approx(_missing(_w), 0.5) and is_equal_approx(_missing(_skull), 1.5), "C052 不是即时回血")
	await _advance_regen(_w, 0.03)
	_check(is_equal_approx(_missing(_w), 0.0) and is_equal_approx(_missing(_skull), 1.0) and is_equal_approx(_missing(_ks), 1.0), "自疗0.5后余量0.5只给缺血最多的碎骨一人")
	_check(str((_w.get("last_medkit_transfer") as Dictionary).get("target", "")) == "skull", "转交记录指向碎骨")
	## 同缺口按稳定角色顺序
	_medkit_layout(0.0, 1.0, 1.0)
	_check(bool(_w.call("apply_pickup", medkit)), "C052：自身满血但队友缺血可领取")
	await _advance_regen(_w, 2.0)
	_check(is_equal_approx(_missing(_ks), 0.0) and is_equal_approx(_missing(_skull), 1.0), "同缺血量按 W→弑君者→碎骨 顺序选弑君者，满预算1只给一人")
	## 96px 边界与到期位置
	_medkit_layout(0.0, 0.0, 1.0, 96.0)
	_w.call("apply_pickup", medkit)
	await _advance_regen(_w, 2.0)
	_check(is_equal_approx(_missing(_skull), 0.0), "96px 边界内可接收")
	_medkit_layout(0.0, 0.5, 1.0, 97.0)
	_w.call("apply_pickup", medkit)
	await _advance_regen(_w, 2.0)
	_check(is_equal_approx(_missing(_skull), 1.0) and is_equal_approx(_missing(_ks), 0.0), "97px 外不选，改给范围内弑君者")
	_medkit_layout(0.0, 0.0, 1.0, 64.0)
	_w.call("apply_pickup", medkit)
	_skull.global_position = _w.global_position + Vector2(200, 0)
	await _advance_regen(_w, 2.0)
	_check(is_equal_approx(_missing(_skull), 1.0) and (_w.get("last_medkit_transfer") as Dictionary).is_empty(), "拾取后队友走远：到期无人可用，余量作废")
	## 倒地队友永不被选；领取失败不消耗
	_medkit_layout(0.0, 1.0, 0.0)
	_ks.set("is_downed", true)
	_check(not bool(_w.call("apply_pickup", medkit)), "自身满血、范围内只有倒地队友：领取失败")
	var pickup: Node2D = (load("res://scene/pickup.tscn") as PackedScene).instantiate() as Node2D
	pickup.set("config", medkit)
	_room.add_child(pickup)
	pickup.call("_on_body_entered", _w)
	_check(not pickup.is_queued_for_deletion() and not bool(pickup.get("_pickup_claimed")), "地上医疗不消耗、领取锁释放")
	_ks.set("is_downed", false)
	_ks.set("current_hp", float(_ks.call("get_max_health")) - 0.5)
	pickup.call("_on_body_entered", _w)
	_check(pickup.is_queued_for_deletion(), "出现可转交队友后真实地面医疗可领取")
	## AI 可用性
	var ai: Node = null
	for node: Node in (_room.get_node("MainlineSquad").get("_ais") as Array):
		if node.has_method("_pickup_is_useful") and node.get("target_body") == _ks:
			ai = node
	if ai != null and ai.get("_target") == null:
		ai.set("_target", _ks)
	if ai != null:
		_medkit_layout(1.0, 0.0, 0.0)
		_check(bool(ai.call("_pickup_is_useful", medkit)), "AI：满血但能转交时判定有用")
		_own([])
		_check(not bool(ai.call("_pickup_is_useful", medkit)), "AI：无C052满血不去捡（原规则）")
		_own(["C052"])
	else:
		_check(false, "找到弑君者的 AI 控制器")
	## C006 与 C029：主预算只算一次加成，转交不再加成
	_own(["C052", "C006"])
	_medkit_layout(0.5, 3.0, 0.0)
	_w.call("apply_pickup", medkit)
	await _advance_regen(_w, 2.0)
	_check(is_equal_approx(_missing(_w), 0.0) and is_equal_approx(_missing(_ks), 2.0), "C006：B=1.5，自疗0.5，转交1.0（不再+0.5）")
	_own(["C052", "C006", "C029"])
	_medkit_layout(0.5, 3.0, 0.0)
	_w.call("apply_pickup", medkit)
	await _advance_regen(_w, 2.0)
	_check(is_equal_approx(_missing(_ks), 2.75), "C006+C029：B=(1+0.5)×0.5=0.75，转交0.25（不再减半）")
	## 连续医疗：max 合并且只结算一次
	_own(["C052"])
	_medkit_layout(0.0, 2.0, 2.0)
	_w.call("apply_pickup", medkit)
	await _advance_regen(_w, 1.0)
	_w.call("apply_pickup", medkit)
	_check(is_equal_approx(float(_w.get("_regen_pending")), 1.0) and is_equal_approx(float(_w.get("_regen_time_left")), 1.0), "连续拾取保持 max 合并（待治疗1、剩余1秒，不重置2秒）")
	await _advance_regen(_w, 2.0)
	await _advance_regen(_w, 2.0)
	_check(is_equal_approx(_missing(_ks) + _missing(_skull), 3.0), "两包合并只结算一次转交（总恢复1）")
	## 拾取者到期前倒地：失效，不转交
	_medkit_layout(0.5, 1.0, 1.0)
	_w.call("apply_pickup", medkit)
	_w.call("force_down")
	await _advance_regen(_w, 2.0)
	_check(is_equal_approx(_missing(_ks), 1.0) and is_equal_approx(_missing(_skull), 1.0), "拾取者倒地后待治疗失效，不借他人结算")
	_w.call("revive")
	## 广域共享保留：碎骨拾取，广域II半包副本先结算，再按剩余缺口转主包余量
	_gs.set("role_effect_levels", {"skull": {"sk_wide": 2}})
	_medkit_layout(1.5, 1.0, 0.5)
	_skull.global_position = _w.global_position + Vector2(64, 0)
	_check(bool(_skull.call("apply_pickup", medkit)), "碎骨拾取医疗（持有广域II）")
	_check(is_equal_approx(float(_w.get("_regen_pending")), 0.5) and is_equal_approx(float(_ks.get("_regen_pending")), 0.5), "广域合法半包副本照常分给范围内两人（C052不取消S）")
	_check(not bool(_w.get("_regen_transferable")) and bool(_skull.get("_regen_transferable")), "副本不是可转交主包，碎骨主包可转交")
	var total_before: float = _missing(_w) + _missing(_ks) + _missing(_skull)
	for actor: Node2D in [_skull, _w, _ks]:
		actor.call("_update_pickup_effects", 2.0)
	await process_frame
	var restored: float = total_before - (_missing(_w) + _missing(_ks) + _missing(_skull))
	_check(is_equal_approx(_missing(_skull), 0.0) and is_equal_approx(_missing(_w), 0.5) and is_equal_approx(_missing(_ks), 0.5), "先自疗、再共享（W 1.5→1.0、弑君者 1.0→0.5），最后按剩余缺口把0.5给W")
	_check(str((_skull.get("last_medkit_transfer") as Dictionary).get("target", "")) == "w", "转交按共享后的剩余缺口选人")
	_check(restored <= 2.0 + 0.0001 and is_equal_approx(restored, 2.0), "预算守恒：总恢复 %.2f ≤ B(1)+S(1)" % restored)
	## 共享已填满原最大缺口目标：无人可用则作废，不新增S
	_medkit_layout(0.5, 0.5, 0.5)
	_skull.global_position = _w.global_position + Vector2(64, 0)
	_skull.call("apply_pickup", medkit)
	for actor: Node2D in [_w, _ks, _skull]:
		actor.call("_update_pickup_effects", 2.0)
	await process_frame
	_check(is_equal_approx(_missing(_w) + _missing(_ks) + _missing(_skull), 0.0) and (_skull.get("last_medkit_transfer") as Dictionary).is_empty(), "共享先补满全部缺口后余量作废，不递归、不再分第二名")
	_gs.set("role_effect_levels", {})
	_own([])

## C051：仅自然请求独立掷骰；roll<0.07 才成功；深拷贝冻结一支；不递归、走原限流队列；信标不触发。
func _support_duplicate() -> void:
	var queue: Array = _battle.get("_support_queue")
	queue.clear()
	_gs.set("role_effect_levels", {})
	_own([])
	_battle.set("support_duplicate_roll_source", Callable(self, "_next_roll"))
	_battle.set("support_duplicate_pick_source", Callable(self, "_next_pick"))
	_roll_calls = 0
	_roll_value = 0.0
	_battle.call("_queue_support_round", Vector2(10, 10), true)
	_check(_roll_calls == 0 and queue.size() == 1, "未持有C051：自然请求不掷骰")
	queue.clear()
	_own(["C051"])
	for value: float in [0.0, 0.069999]:
		_roll_calls = 0
		_roll_value = value
		_battle.call("_queue_support_round", Vector2(10, 10), true)
		_check(_roll_calls == 1 and queue.size() == 2, "roll=%.6f 成功追加一支" % value)
		_check(str(queue[0]["template"]) == str(queue[1]["template"]) and queue[0]["roster"] == queue[1]["roster"] and (queue[1]["point"] as Vector2) == Vector2(10, 10), "默认兜底队同样可复制，同门坐标")
		(queue[0]["roster"] as Array).append("probe_mutation")
		_check(not (queue[1]["roster"] as Array).has("probe_mutation"), "复制队 roster 深拷贝，不共享可变数组")
		queue.clear()
	for value: float in [0.07, 0.99]:
		_roll_calls = 0
		_roll_value = value
		_battle.call("_queue_support_round", Vector2(10, 10), true)
		_check(_roll_calls == 1 and queue.size() == 1, "roll=%.2f 失败（等于0.07不触发）" % value)
		queue.clear()
	_roll_calls = 0
	_roll_value = 0.0
	_battle.call("_queue_support_round", Vector2(10, 10))
	_check(_roll_calls == 0 and queue.size() == 1, "非自然请求（默认来源）不掷骰")
	queue.clear()
	_check(bool(_battle.call("request_emergency_reinforcements")), "紧急召唤被接受")
	_check(_roll_calls == 0, "信标/紧急召唤不触发C051")
	queue.clear()
	## 多系列同时持有：同轮只出一支系列队，C051 复制的就是它
	_gs.set("role_effect_levels", {"w": {"w_compatriots": 3}, "kingslayer": {"ks_usurp": 3}, "skull": {"sk_reunion": 3}})
	_own(["C051", "C045"])
	var catalog: Script = load("res://scene/combat/reinforcement_catalog.gd") as Script
	var probe: RandomNumberGenerator = RandomNumberGenerator.new()
	var series_seed: int = -1
	for seed_value: int in range(2000):
		probe.seed = seed_value
		if str((catalog.call("roll_round", probe) as Array)[0]["template"]) != "support_placeholder":
			series_seed = seed_value
			break
	_check(series_seed >= 0, "找到出系列队的可复现种子")
	var rng: RandomNumberGenerator = _battle.get("_rng")
	queue.clear()
	rng.seed = series_seed
	_pick_value = 0
	_roll_value = 0.0
	_battle.call("_queue_support_round", Vector2(20, 20), true)
	_check(queue.size() == 2, "系列队替换默认队，C051 追加后共2支")
	if queue.size() == 2:
		_check(str(queue[1]["template"]) == str(queue[0]["template"]) and queue[1]["roster"] == queue[0]["roster"], "追加的是本轮系列队，含等级与C045扩编")
		_check((queue[1]["roster"] as Array).size() == 7, "III级+扩编共7人随快照保留")
	## 入队后改变状态不重抽
	_gs.set("role_effect_levels", {})
	_own(["C051"])
	_check((queue[1]["roster"] as Array).size() == 7, "排队期间降级/失去C045不改已排队伍")
	## 限流：已满时追加队留队，flush 多次不再掷骰
	var rules: Resource = (_battle.get("rules") as Resource).duplicate()
	rules.set("max_support_units", int(_battle.call("_team_count", "support")))
	_battle.set("rules", rules)
	_roll_calls = 0
	var before: int = queue.size()
	for index: int in range(10):
		_battle.call("_flush_support_queue")
	_check(queue.size() == before and _roll_calls == 0, "限流满时追加队留在原队列，flush十次不再掷骰")
	queue.clear()
	## 真实自然到期入口：门计时到期才请求一次
	rules.set("max_support_units", 99)
	_battle.set("support_duplicates", 0)
	var doors: Array = _battle.get("doors")
	var natural_door: Node = null
	for door: Node in doors:
		if door.get("initial_blue") != true or door.get("captured") == true:
			natural_door = door
	_check(natural_door != null, "房间有友方红门")
	if natural_door != null:
		for door: Node in doors:
			door.set("support_left", 999.0)
		natural_door.set("support_left", 0.01)
		_roll_calls = 0
		_roll_value = 0.0
		_battle.call("_process_support_reinforcements", 0.02)
		_check(_roll_calls == 1 and int(_battle.get("support_duplicates")) == 1, "真实红门自然到期：掷骰一次并追加一支")
		_battle.call("_process_support_reinforcements", 0.02)
		_check(_roll_calls == 1, "未到下一次自然请求不重复掷骰")
	_battle.set("support_duplicate_roll_source", Callable())
	_battle.set("support_duplicate_pick_source", Callable())
	_gs.set("role_effect_levels", {})
	_own([])

## 主流程。
func _run() -> void:
	_gs = root.get_node("GameState")
	_gs.call("reset_run")
	_rewards = load("res://scene/chapter4/chapter4_rewards.gd") as Script
	await _enter()
	_check(_w != null and _ks != null and _skull != null and _battle != null, "三名真实角色与真实援军调度就绪")
	if _w == null or _ks == null or _skull == null or _battle == null:
		await _finish()
		return
	_data()
	await _detail_ui()
	_stats()
	_bullets()
	_enemy_slow()
	_melee()
	await _medkit()
	_support_duplicate()
	await _finish()

## 清理并退出。
func _finish() -> void:
	if _gs != null:
		_gs.call("reset_run")
	_members.clear()
	_battle = null
	if is_instance_valid(_room):
		current_scene = null
		_room.queue_free()
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.2, true, false, true).timeout
	print("P2_COLLECTIBLES checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)
