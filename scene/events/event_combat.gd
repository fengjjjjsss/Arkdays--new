## ===== 实体事件战斗：单人限时擂台、残血内讧和一波伏击 =====
extends Node

signal finished(won: bool)
const CONFIG_PATH: String = "res://resources/config/event_combat.json"
var controller: Node = null ## 交互控制器，不接管房间波次。
var room: Node2D = null ## 真实地图。
var rules: Dictionary = {} ## 独立事件配置。
var enemies: Array[Node2D] = [] ## 本次仅清除本场敌人。
var active: bool = false ## 选择前陈列敌人不发动攻击。
var mode: String = "" ## duel/infighting/ambush。
var time_limit: float = 0.0 ## 与真实开战档位共用计时上限。
var remaining: int = 0 ## 本场存活目标。
var seconds_left: float = 0.0 ## 仅擂台计时。
var fighter: Node2D = null ## 参赛角色。
var party_snapshot: Array[Dictionary] = [] ## 擂台无惩罚恢复代价。
var previous_role: String = "" ## 结束恢复原主控。
var previous_autoplay: bool = false ## 恢复开发托管。
var tier: int = 0 ## 挑战档位。
var duel_baseline: Array[int] = [] ## 擂台结束清理赛内新增的危险体。
var _brawl: Array[Dictionary] = [] ## 内讧演出：两两扭打的敌人对 {a,b,home_a,home_b,wait,turn}。
var _brawl_hits: int = 0 ## 已演出的出手次数，轮换喊话与火花方向。
var _brawl_tweens: Array[Tween] = [] ## 演出补间；开战时全部停止。
const BRAWL_INTERVAL: float = 0.75 ## 每对敌人两次出手的间隔。
const BRAWL_LUNGE: float = 7.0 ## 出手前冲距离（像素）。
const BRAWL_KNOCKBACK: float = 3.0 ## 挨打后退距离（像素）。

## 所有资源独立读取，普通波次不会被本事件重新启用。
func setup(owner_controller: Node) -> void:
	controller = owner_controller
	room = controller.get("room") as Node2D
	rules = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH)) as Dictionary

## 战斗前残血敌人分成两伙、两两扭打（演出），确认后启用同一批实例。
func prepare_infighting() -> void:
	if not enemies.is_empty():
		return
	var chapter: int = int(controller.get("chapter"))
	var roster: Array = rules["infighting"]["enemies_by_chapter"].get(str(chapter),rules["infighting"]["enemies_by_chapter"]["2"])
	_brawl.clear()
	for index: int in range(roster.size()):
		var pair: int = int(index / 2.0)
		## 三对排在房间上半部，中间一对略高，避开主控入场点与下方选项箱。
		var center: Vector2 = Vector2(96.0 + float(pair % 3) * 48.0, 64.0 - float(pair % 2) * 10.0)
		var left_side: bool = index % 2 == 0
		var enemy: Node2D = _spawn(str(roster[index]),center + Vector2(-11.0 if left_side else 11.0, 0.0))
		enemy.set("current_hp",maxf(1.0,float(enemy.get("max_hp"))*float(rules["infighting"]["health_fraction"])))
		_face(enemy, not left_side)
		if not left_side:
			var foe: Node2D = enemies[enemies.size() - 2]
			_brawl.append({"a": foe, "b": enemy, "home_a": foe.position, "home_b": enemy.position, "wait": 0.25 + 0.3 * float(pair), "turn": pair % 2})
		enemy.process_mode = Node.PROCESS_MODE_DISABLED
		enemy.remove_from_group(&"enemy")
		enemy.set("collision_layer",0)
		enemy.set("collision_mask",0)
		var area: Area2D = enemy.get_node_or_null("ToachDamageArea") as Area2D
		if area != null:
			area.collision_mask = 0

## 锁出口只在战斗真正开始后执行，单人擂台不会影响其他场景切人。
func start(kind: String, selected_tier: int = 0, role: String = "") -> bool:
	if active:
		return false
	mode = kind
	tier = clampi(selected_tier,0,2)
	if mode == "duel" and not _prepare_duelist(role):
		return false
	if room.has_method("start_event_combat"):
		room.call("start_event_combat")
	else:
		room.set("room_cleared",false)
		for exit: Node in room.get("exits"):
			exit.call("deactivate")
	if mode == "duel":
		time_limit = float(rules["duel"]["tiers"][tier]["seconds"])
		seconds_left = time_limit
		_spawn(str(rules["duel"]["tiers"][tier]["enemy"]),Vector2(218,85))
	elif mode == "infighting":
		prepare_infighting()
		_stop_brawl()
		for enemy: Node2D in enemies:
			enemy.add_to_group(&"enemy")
			enemy.set("collision_layer",4)
			enemy.set("collision_mask",1|16)
			enemy.process_mode = Node.PROCESS_MODE_INHERIT
			var area: Area2D = enemy.get_node_or_null("ToachDamageArea") as Area2D
			if area != null:
				area.collision_mask = 2
	elif mode == "ambush":
		## 独立伏击房：主控从底部中央入场，八名精英分两排压在高台北侧。
		var roster: Array = rules["ambush"]["enemies"]
		for index: int in range(roster.size()):
			_spawn(str(roster[index]),Vector2(72+(index%4)*80,56+int(index/4)*48))
	else:
		return false
	remaining = enemies.size()
	active = true
	return true

## 直接使用已有敌人场景/配置；独立直升机仍使用第四层完整武器和坠毁行为。
func _spawn(key: String, at: Vector2) -> Node2D:
	var enemy: Node2D = null
	if key == "helicopter":
		var data: Chapter4ActorConfig = (load("res://resources/enemies/common/chapter4_helicopter.tres") as Chapter4ActorConfig).duplicate() as Chapter4ActorConfig
		data.pickup_drop_chance = 0.0
		var actor: Chapter4Actor = Chapter4Actor.new()
		actor.configure(data,"enemy",null,Vector2.ZERO)
		enemy = actor
	else:
		enemy = (load(EnemyPaths.scene_path(key)) as PackedScene).instantiate() as Node2D
		var data: EnemyConfig = enemy.get("config").duplicate() as EnemyConfig
		data.pickup_drop_chance = 0.0
		enemy.set("config",data)
	enemy.position = at
	enemy.set_meta(&"event_enemy",true)
	room.add_child(enemy)
	enemies.append(enemy)
	return enemy

## 仅参赛者保留战斗输入与敌方索敌资格，旁观者隐藏停用并保存原状态。
func _prepare_duelist(role: String) -> bool:
	var manager: Node = room.get_node_or_null("MainlineSquad")
	if manager == null:
		return false
	var members: Array = manager.get("members")
	var selected: int = -1
	for index: int in range(members.size()):
		var actor: Node2D = members[index] as Node2D
		if GameState.role_of(actor) == role and actor.get("is_downed") != true:
			selected = index
	if selected < 0:
		return false
	duel_baseline.clear()
	for node: Node in room.get_children():
		duel_baseline.append(node.get_instance_id())
	previous_role = GameState.squad_controlled_role
	previous_autoplay = bool(manager.get("player_autoplay"))
	manager.set("player_autoplay",false)
	manager.call("_select_member",selected)
	for ai: Node in manager.get("_ais"):
		ai.set("enabled",false)
	fighter = members[selected] as Node2D
	manager.set_meta(&"event_duel",self)
	party_snapshot.clear()
	for actor: Node2D in members:
		var saved: Dictionary = {"actor":actor,"position":actor.global_position,"process_mode":actor.process_mode,"visible":actor.visible,"layer":actor.get("collision_layer"),"mask":actor.get("collision_mask"),"player_group":actor.is_in_group(&"player"),"hp":actor.get("current_hp"),"shield":actor.get("shield_cells"),"downed":actor.get("is_downed")}
		for field: String in ["bomb_cells","dodge_charges","grenade_charges","is_invincible","invincible_time_left","last_stand_used","last_stand_left","dodge_protection_left","dodge_time_left"]:
			if _has_property(actor,field):
				saved[field] = actor.get(field)
		var status: RefCounted = actor.get("status") as RefCounted
		var status_copy: Dictionary = {}
		for property: Dictionary in status.get_property_list():
			if int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE and int(property["type"]) in [TYPE_BOOL,TYPE_INT,TYPE_FLOAT]:
				status_copy[str(property["name"])] = status.get(str(property["name"]))
		saved["status"] = status_copy
		party_snapshot.append(saved)
		if actor != fighter:
			actor.process_mode = Node.PROCESS_MODE_DISABLED
			actor.hide()
			actor.remove_from_group(&"player")
			actor.set("collision_layer",0)
			actor.set("collision_mask",0)
	fighter.global_position = Vector2(72,115)
	return true

## 读取角色独有库存前检查属性，避免在其他角色上读不存在字段。
func _has_property(node: Node, field: String) -> bool:
	for property: Dictionary in node.get_property_list():
		if str(property["name"]) == field:
			return true
	return false

## 真实游戏时间推进，暂停时不走表；先判倒地，再判全灭与超时。
func _process(delta: float) -> void:
	if not active:
		if not _brawl.is_empty():
			_tick_brawl(delta)
		return
	if mode == "duel" and (not is_instance_valid(fighter) or fighter.get("is_downed") == true):
		finish(false)
		return
	var alive: int = 0
	for enemy: Node2D in enemies:
		if is_instance_valid(enemy) and not enemy.is_queued_for_deletion() and enemy.get("is_dead") != true and float(enemy.get("current_hp")) > 0.0:
			alive += 1
	remaining = alive
	if alive == 0:
		finish(true)
	elif mode == "duel":
		seconds_left = maxf(0.0,seconds_left-delta)
		if seconds_left <= 0.0:
			finish(false)

## 擂台失败/超时与成功都恢复进场生命、护盾及技能；普通伏击保留正常战斗损耗。
func finish(won: bool) -> void:
	if not active:
		return
	active = false
	remaining = 0
	for enemy: Node2D in enemies:
		if is_instance_valid(enemy):
			enemy.queue_free()
	enemies.clear()
	if mode == "duel":
		_clear_projectiles()
		for saved: Dictionary in party_snapshot:
			var actor: Node2D = saved["actor"] as Node2D
			if not is_instance_valid(actor):
				continue
			if actor.get("is_downed") == true and not bool(saved["downed"]):
				actor.call("revive")
			actor.set("current_hp",saved["hp"])
			actor.set("shield_cells",saved["shield"])
			actor.emit_signal("hp_changed",float(saved["hp"]))
			actor.emit_signal("shield_changed",float(saved["shield"]))
			for field: String in ["bomb_cells","dodge_charges","grenade_charges","is_invincible","invincible_time_left","last_stand_used","last_stand_left","dodge_protection_left","dodge_time_left"]:
				if saved.has(field):
					actor.set(field,saved[field])
			var status: RefCounted = actor.get("status") as RefCounted
			for field: String in saved["status"]:
				status.set(field,saved["status"][field])
			actor.set("velocity",Vector2.ZERO)
			actor.global_position = saved["position"]
			actor.set("process_mode",int(saved["process_mode"]))
			actor.visible = bool(saved["visible"])
			actor.set("collision_layer",saved["layer"])
			actor.set("collision_mask",saved["mask"])
			if bool(saved["player_group"]):
				actor.add_to_group(&"player")
		var manager: Node = room.get_node_or_null("MainlineSquad")
		if manager != null:
			manager.remove_meta(&"event_duel")
			manager.set("player_autoplay",previous_autoplay)
			var members: Array = manager.get("members")
			for index: int in range(members.size()):
				if GameState.role_of(members[index]) == previous_role:
					manager.call("_select_member",index)
	finished.emit(won)

## ===== 内讧演出：敌人停用期间由本节点驱动，只改位置/朝向/颜色，不结算伤害 =====

## 每对轮流出手：前冲、对方闪白后退、接触点迸出火花，偶尔喊一句。
func _tick_brawl(delta: float) -> void:
	for pair: Dictionary in _brawl:
		var a: Node2D = pair["a"] as Node2D
		var b: Node2D = pair["b"] as Node2D
		if not is_instance_valid(a) or not is_instance_valid(b):
			continue
		_step_frames(a)
		_step_frames(b)
		pair["wait"] = float(pair["wait"]) - delta
		if float(pair["wait"]) > 0.0:
			continue
		pair["wait"] = BRAWL_INTERVAL + 0.25 * float(_brawl_hits % 3)
		var a_turn: bool = int(pair["turn"]) % 2 == 0
		pair["turn"] = int(pair["turn"]) + 1
		var attacker: Node2D = a if a_turn else b
		var defender: Node2D = b if a_turn else a
		var attacker_home: Vector2 = pair["home_a"] if a_turn else pair["home_b"]
		var defender_home: Vector2 = pair["home_b"] if a_turn else pair["home_a"]
		_strike(attacker, defender, attacker_home, defender_home)


## 一次出手：攻击者冲向对方再收回，对方闪白、被击退，接触点火花与喊话。
func _strike(attacker: Node2D, defender: Node2D, attacker_home: Vector2, defender_home: Vector2) -> void:
	var direction: Vector2 = (defender_home - attacker_home).normalized()
	var lunge: Tween = _brawl_tween()
	lunge.tween_property(attacker, "position", attacker_home + direction * BRAWL_LUNGE, 0.08)
	lunge.tween_property(attacker, "position", attacker_home, 0.16)
	var recoil: Tween = _brawl_tween()
	recoil.tween_interval(0.07)
	recoil.tween_property(defender, "position", defender_home + direction * BRAWL_KNOCKBACK, 0.05)
	recoil.tween_property(defender, "position", defender_home, 0.2)
	var sprite: CanvasItem = defender.get_node_or_null("AnimatedSprite2D") as CanvasItem
	if sprite != null:
		var flash: Tween = _brawl_tween()
		flash.tween_interval(0.07)
		flash.tween_property(sprite, "modulate", Color(2.2, 2.2, 2.2), 0.01)
		flash.tween_property(sprite, "modulate", Color.WHITE, 0.14)
	_sparks((attacker_home + defender_home) * 0.5 + Vector2(0.0, -8.0), direction)
	_brawl_hits += 1
	if _brawl_hits % 3 == 1 and room.get_node_or_null("BrawlShout") == null:
		var lines: Array = rules["infighting"].get("brawl_lines", [])
		if not lines.is_empty():
			_shout(attacker, str(lines[_brawl_hits % lines.size()]))


## 停用敌人的动画不会自己推进：按真实时间逐帧换帧，形成扭打的身体抖动。
func _step_frames(enemy: Node2D) -> void:
	var sprite: AnimatedSprite2D = enemy.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite == null or sprite.sprite_frames == null or not sprite.sprite_frames.has_animation(sprite.animation):
		return
	var count: int = sprite.sprite_frames.get_frame_count(sprite.animation)
	if count > 0:
		sprite.frame = (int(float(Time.get_ticks_msec()) / 110.0) + enemy.get_instance_id() % 7) % count


## 面向对手：原素材默认朝右，右侧一方水平翻转。
func _face(enemy: Node2D, face_left: bool) -> void:
	var sprite: AnimatedSprite2D = enemy.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite != null:
		sprite.flip_h = face_left
	var outline: AnimatedSprite2D = enemy.get("_elite_outline") as AnimatedSprite2D
	if outline != null:
		outline.flip_h = face_left


## 4 粒硬边火花沿击打方向迸开后淡出。
func _sparks(point: Vector2, direction: Vector2) -> void:
	for index: int in range(4):
		var spark: ColorRect = ColorRect.new()
		spark.size = Vector2(1.0, 1.0)
		spark.color = Color("ffd27a") if index % 2 == 0 else Color("ffffff")
		spark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		spark.position = point
		room.add_child(spark)
		var spread: Vector2 = direction.rotated(deg_to_rad(-50.0 + 33.0 * float(index))) * (5.0 + float(index % 2) * 3.0)
		var tween: Tween = spark.create_tween()
		tween.set_parallel(true)
		tween.tween_property(spark, "position", point + spread, 0.22)
		tween.tween_property(spark, "modulate:a", 0.0, 0.22)
		tween.chain().tween_callback(spark.queue_free)


## 头顶短句：世界坐标小字，上浮后消失。
func _shout(speaker: Node2D, line: String) -> void:
	var label: Label = Label.new()
	label.text = line
	label.theme = preload("res://resources/ui/floor2_shared_theme.tres")
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", Color("ff8a6a"))
	label.add_theme_color_override("font_outline_color", Color(0.03, 0.03, 0.06))
	label.add_theme_constant_override("outline_size", 4)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.scale = Vector2(0.5, 0.5)
	label.size = label.get_minimum_size()
	label.position = speaker.position + Vector2(-label.size.x * 0.25, -34.0)
	label.name = "BrawlShout"
	room.add_child(label)
	var tween: Tween = label.create_tween()
	tween.tween_property(label, "position:y", label.position.y - 6.0, 1.1)
	tween.parallel().tween_property(label, "modulate:a", 0.0, 1.1).set_delay(0.6)
	tween.tween_callback(label.queue_free)


## 演出补间统一登记，开战时一并停止，避免旧补间把已启用的敌人拉回原位。
func _brawl_tween() -> Tween:
	if _brawl_tweens.size() > 24:
		_brawl_tweens = _brawl_tweens.filter(func(old: Tween) -> bool: return old != null and old.is_valid())
	var tween: Tween = create_tween()
	_brawl_tweens.append(tween)
	return tween


## 开战：结束演出，敌人归位、恢复颜色，交给真实 AI。
func _stop_brawl() -> void:
	for tween: Tween in _brawl_tweens:
		if tween != null and tween.is_valid():
			tween.kill()
	_brawl_tweens.clear()
	for pair: Dictionary in _brawl:
		for side: String in ["a", "b"]:
			var enemy: Node2D = pair[side] as Node2D
			if not is_instance_valid(enemy):
				continue
			enemy.position = pair["home_" + side]
			var sprite: CanvasItem = enemy.get_node_or_null("AnimatedSprite2D") as CanvasItem
			if sprite != null:
				sprite.modulate = Color.WHITE
	_brawl.clear()


## 演出进行中的扭打对数（回归测试读取）。
func brawl_pairs() -> int:
	return _brawl.size()


## 结束单人挑战时销毁遗留敌弹、爆炸和陷阱，避免恢复后承受赛内伤害。
func _clear_projectiles() -> void:
	for node: Node in room.get_children():
		if node == self or node == controller or node.get_instance_id() in duel_baseline:
			continue
		var path: String = str(node.get_script().resource_path) if node.get_script() != null else ""
		if not duel_baseline.is_empty() or node.is_in_group(&"bullet") or node.is_in_group(&"enemy_projectile") or path.get_file() in ["bullet.gd","chapter4_projectile.gd","explosion.gd","time_bomb.gd","skull_grenade.gd","collectible_effect.gd"]:
			node.queue_free()
