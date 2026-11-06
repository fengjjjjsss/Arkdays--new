extends Node
class_name SquadBarks

## ===== 按战斗事件触发的头顶台词，减少持续输出时的重复喊话 =====
const SHARED_THEME: Theme = preload("res://resources/ui/floor2_shared_theme.tres")
const W_LINES: Array[String] = ["BOOM！！hhhhh~", "是谁会抽中大奖呢？", "可别被自己的血呛到了", "哈~吉~马~路~哟~", "喜欢我指甲 的颜色吗？", "任务简报都是废纸"]
const KINGSLAYER_LINES: Array[String] = ["哭泣吧，那是你的遗言", "我将杀死冠冕", "小心烟雾", "危险，闪开！", "怨恨吧"]
const SKULL_LINES: Array[String] = ["等着我，米莎", "仇恨滋生仇恨......", "这一次，我不会退后。", "整合运动，继续前进。"]
const SHARED_LINES: Array[String] = ["干得漂亮", "小心些", "我来救援"]
const SKULL_MISHA_LINE: String = "跟着我，米莎" ## 米莎在身边时替换碎骨的第一句。
const MISHA_BATTLE_LINES: Array[String] = ["感染者，为何自相残杀", "这就是......战场", "我到底该相信谁"]
const MISHA_DOWNED_LINE: String = "不要倒下"
const MISHA_RESCUE_LINE: String = "一定要撑住"
const MISHA_SUPPLY_LINE: String = "我带来了补给，加油"
## 骨肉每升一级说一句，对应救援、拾取、榴弹。
const MISHA_GROWTH_LINES: Array[String] = ["这次换我来救你们", "这些交给我，你们别停", "亚历克斯，我和你一起打"]
const MISHA_BATTLE_RANGE: float = 170.0 ## 附近有敌人才算在打仗；第五层远处的驻军不触发。
const BARK_COOLDOWN: float = 24.0
const EVENT_COOLDOWN: float = 14.0
const GLOBAL_COOLDOWN: float = 8.0
const SUBTITLE_SECONDS: float = 3.0
const KINGSLAYER_WARNING_INTERVAL: float = 32.0
@export_range(0.0, 1.0) var kingslayer_warning_chance: float = 0.2 ## 遇到真实危险时的喊话概率
@export_range(0.0, 1.0) var common_bark_chance: float = 0.25 ## 普通关切/称赞占比
@export_range(0.0, 1.0) var pickup_bark_chance: float = 0.35 ## 攻速与穿甲拾取概率
@export_range(0.0, 1.0) var explosion_bark_chance: float = 0.4 ## 实际爆炸击杀概率
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _members: Array[Node2D] = []
var _states: Dictionary = {}
var _canvas: CanvasLayer = null
var _enabled: bool = false
var _global_cooldown: float = 0.0
var _sense_left: float = 0.0
var _watched: Dictionary = {}
var _connections: Array[Dictionary] = []
var _misha: Node2D = null ## 随队的米莎；不在 _members 里，只共用字幕状态与全局冷却。

## 字幕保持像素字体与原世界到画布的位置关系。
func _ready() -> void:
	_rng.randomize()
	_canvas = CanvasLayer.new()
	_canvas.layer = 6
	add_child(_canvas)

## 绑定真实生命/复活信号，队友关切和救援台词不依靠随机计时。
func bind_members(members: Array[Node2D]) -> void:
	stop()
	_members.assign(members)
	for index: int in range(_members.size()):
		var member: Node2D = _members[index]
		var label: Label = _make_label()
		_states[member.get_instance_id()] = {"label": label, "cooldown": 5.0 + float(index) * 3.0, "life": 0.0, "shot": 0.0, "attack": -1.0, "cast": 0.0, "line": 0, "hp": member.get("current_hp"), "rescuing": false, "formed": false, "danger": false, "warning_left": 0.0, "pending": "", "priority": 0, "expires": 0.0, "flavor_left": 0.0, "since_spoken": 100.0, "kills": 0, "burst_left": 0.0}
		var pickup_callback: Callable = _on_pickup_received.bind(weakref(member))
		member.connect("pickup_received", pickup_callback)
		_connections.append({"node": weakref(member), "signal": "pickup_received", "callback": pickup_callback})
		var hp_callback: Callable = _on_hp_changed.bind(weakref(member))
		var revive_callback: Callable = _on_revived.bind(weakref(member))
		member.connect("hp_changed", hp_callback)
		member.connect("member_revived", revive_callback)
		_connections.append({"node": weakref(member), "signal": "hp_changed", "callback": hp_callback})
		_connections.append({"node": weakref(member), "signal": "member_revived", "callback": revive_callback})
	if is_instance_valid(_misha):
		bind_misha(_misha)

## 头顶字幕标签。
func _make_label() -> Label:
	var label: Label = Label.new()
	label.theme = SHARED_THEME
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_outline_color", Color(0.03, 0.03, 0.06))
	label.add_theme_constant_override("outline_size", 3)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.hide()
	_canvas.add_child(label)
	return label

## 绑定米莎；队员名单重绑时跟着重建字幕状态。
func bind_misha(misha: Node2D) -> void:
	_misha = misha
	_states[misha.get_instance_id()] = {"label": _make_label(), "cooldown": 14.0, "life": 0.0, "line": _rng.randi_range(0, MISHA_BATTLE_LINES.size() - 1), "pending": "", "priority": 0, "expires": 0.0, "flavor_left": 0.0, "since_spoken": 100.0, "downed": _downed_count(), "kneeling": misha.call("_kneeling"), "growth": MishaState.level()}
	var supply_callback: Callable = _queue_misha.bind(MISHA_SUPPLY_LINE, 70)
	misha.connect("supply_delivered", supply_callback)
	_connections.append({"node": weakref(misha), "signal": "supply_delivered", "callback": supply_callback})

## 剧情与战斗结束时清字幕及过期事件，不留下战后喊话队列。
func set_enabled(value: bool) -> void:
	_enabled = value
	if not value:
		for state: Dictionary in _states.values():
			(state["label"] as Label).hide()
			state["life"] = 0.0
			state["pending"] = ""
			state["priority"] = 0

## 解除真实节点信号与弱引用观察，重绑不会叠加回调。
func stop() -> void:
	_enabled = false
	for connection: Dictionary in _connections:
		var member: Node = (connection["node"] as WeakRef).get_ref() as Node
		if is_instance_valid(member) and member.is_connected(connection["signal"], connection["callback"]):
			member.disconnect(connection["signal"], connection["callback"])
	_connections.clear()
	for state: Dictionary in _states.values():
		var label: Label = state["label"] as Label
		if is_instance_valid(label):
			label.queue_free()
	_states.clear()
	_members.clear()
	_watched.clear()
	_global_cooldown = 0.0

## 只保留最新有用事件；危险/救援优先，不把冷却期间积压台词逐句播放。
func _queue_line(member: Node2D, line: String, priority: int) -> void:
	if not _enabled or not is_instance_valid(member) or not _states.has(member.get_instance_id()) or bool(member.get("is_downed")) or str(member.get("role_id")) not in ["w", "kingslayer", "skullshatterer"]:
		return
	var state: Dictionary = _states[member.get_instance_id()]
	if priority >= int(state["priority"]):
		state["pending"] = line
		state["priority"] = priority
		state["expires"] = 4.0
		if priority >= 80:
			state["cooldown"] = 0.0
		elif priority >= 60:
			state["cooldown"] = minf(float(state["cooldown"]), maxf(0.0, EVENT_COOLDOWN - float(state["since_spoken"])))

## 真实受伤后由搭档提醒，不让受伤者自言自语。
func _on_hp_changed(hp: float, member_ref: WeakRef) -> void:
	var member: Node2D = member_ref.get_ref() as Node2D
	if not is_instance_valid(member) or not _states.has(member.get_instance_id()):
		return
	var state: Dictionary = _states[member.get_instance_id()]
	if hp < float(state["hp"]) and _rng.randf() < common_bark_chance:
		for partner: Node2D in _members:
			if partner != member:
				_queue_line(partner, SHARED_LINES[1], 60)
	state["hp"] = hp

## 成功被队友救起后，获救者回应搭档。
func _on_revived(_member: Node, member_ref: WeakRef) -> void:
	var member: Node2D = member_ref.get_ref() as Node2D
	_queue_line(member, SHARED_LINES[0], 70)

## 观察实际敌人退场和最后伤害来源，不把波次数量下降猜成击杀。
func _watch_enemies() -> void:
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		if not _watched.has(node.get_instance_id()):
			_watched[node.get_instance_id()] = true
			var callback: Callable = _on_enemy_exit.bind(weakref(node))
			node.tree_exiting.connect(callback)
			_connections.append({"node": weakref(node), "signal": "tree_exiting", "callback": callback})

## 击败高威胁目标或短时连杀才互相称赞，普通每次攻击不会触发。
func _on_enemy_exit(enemy_ref: WeakRef) -> void:
	var enemy: Node = enemy_ref.get_ref() as Node
	if not _enabled or not is_instance_valid(enemy) or enemy.get("is_dead") != true:
		return
	var source_ref: WeakRef = enemy.get("last_damage_source") as WeakRef
	var source: Node2D = source_ref.get_ref() as Node2D if source_ref != null else null
	if source == null or not _states.has(source.get_instance_id()) or str(source.get("role_id")) not in ["w", "kingslayer", "skullshatterer"]:
		return
	var state: Dictionary = _states[source.get_instance_id()]
	if enemy.get("last_damage_kind") == &"explosion" and _rng.randf() < explosion_bark_chance:
		_queue_line(source, _role_event_line(source, W_LINES[0], KINGSLAYER_LINES[0], 1), 80)
	state["kills"] = int(state["kills"]) + 1
	state["burst_left"] = 5.0
	if (enemy.get("is_elite") == true or int(enemy.get("max_hp")) >= 10 or int(state["kills"]) >= 3) and _rng.randf() < common_bark_chance:
		for partner: Node2D in _members:
			if partner != source:
				_queue_line(partner, SHARED_LINES[0], 50)
		state["kills"] = 0

## 行动、救援起手、强化与真实危险改变时检查台词；同场字幕至少间隔8秒。
func _process(delta: float) -> void:
	if not _enabled:
		return
	_global_cooldown = maxf(0.0, _global_cooldown - delta)
	_sense_left -= delta
	var sense: bool = _sense_left <= 0.0
	if sense:
		_sense_left = 0.25
		_watch_enemies()
	for member: Node2D in _members:
		if not is_instance_valid(member) or not _states.has(member.get_instance_id()) or str(member.get("role_id")) not in ["w", "kingslayer", "skullshatterer"]:
			continue
		var state: Dictionary = _states[member.get_instance_id()]
		state["since_spoken"] = float(state["since_spoken"]) + delta
		state["cooldown"] = maxf(0.0, float(state["cooldown"]) - delta)
		state["flavor_left"] = maxf(0.0, float(state["flavor_left"]) - delta)
		state["warning_left"] = maxf(0.0, float(state["warning_left"]) - delta)
		state["burst_left"] = maxf(0.0, float(state["burst_left"]) - delta)
		if float(state["burst_left"]) <= 0.0:
			state["kills"] = 0
		state["expires"] = maxf(0.0, float(state["expires"]) - delta)
		if float(state["expires"]) <= 0.0:
			state["pending"] = ""
			state["priority"] = 0
		state["life"] = maxf(0.0, float(state["life"]) - delta)
		if member.get("is_downed") == true:
			state["life"] = 0.0
		_update_subtitle(member, state)
		var kingslayer: bool = member.get("role_id") == "kingslayer"
		var rescuing: bool = bool(member.get("is_rescuing"))
		if rescuing and not bool(state["rescuing"]):
			_queue_line(member, SHARED_LINES[2], 90)
		state["rescuing"] = rescuing
		if not rescuing and str(state["pending"]) == SHARED_LINES[2]:
			state["pending"] = ""
			state["priority"] = 0
		if sense:
			var danger: bool = _near_danger(member)
			if danger and not bool(state["danger"]) and (not kingslayer or (float(state["warning_left"]) <= 0.0 and _rng.randf() < kingslayer_warning_chance)):
				_queue_line(member, KINGSLAYER_LINES[3] if kingslayer else SHARED_LINES[1], 80)
			state["danger"] = danger
		var timer: Timer = member.get("shooting_timer") as Timer
		var shot: float = timer.time_left if timer != null else 0.0
		var attack: float = float(member.get("_attack_elapsed"))
		var cast: float = float(member.get("_grenade_cast_left")) if member.get("role_id") == "skullshatterer" else 0.0
		var action_started: bool = cast > float(state["cast"]) + 0.01 or shot > float(state["shot"]) + 0.01 or (attack >= 0.0 and (float(state["attack"]) < 0.0 or attack < float(state["attack"])))
		state["shot"] = shot
		state["attack"] = attack
		state["cast"] = cast
		if action_started and float(state["flavor_left"]) <= 0.0 and float(state["cooldown"]) <= 0.0 and _global_cooldown <= 0.0 and str(state["pending"]).is_empty() and not get_tree().get_nodes_in_group(&"enemy").is_empty():
			var line: int = int(state["line"])
			_queue_line(member, _attack_line(member, line), 10)
			state["line"] = line + 1
		if member.get("is_downed") == true or str(state["pending"]).is_empty() or float(state["cooldown"]) > 0.0 or _global_cooldown > 0.0:
			continue
		_show_line(member, str(state["pending"]), int(state["priority"]))
	_tick_misha(delta, sense)

## 米莎的台词：队员倒地、开始救援、交付道具时开口，附近有敌人时低频自语；被掳走时不说话。
func _tick_misha(delta: float, sense: bool) -> void:
	if _misha == null:
		return
	if not is_instance_valid(_misha):
		_drop_misha()
		return
	var state: Dictionary = _states[_misha.get_instance_id()]
	state["since_spoken"] = float(state["since_spoken"]) + delta
	state["cooldown"] = maxf(0.0, float(state["cooldown"]) - delta)
	state["flavor_left"] = maxf(0.0, float(state["flavor_left"]) - delta)
	state["expires"] = maxf(0.0, float(state["expires"]) - delta)
	if float(state["expires"]) <= 0.0:
		state["pending"] = ""
		state["priority"] = 0
	state["life"] = maxf(0.0, float(state["life"]) - delta)
	if not _misha.visible or bool(_misha.call("is_carried")):
		state["life"] = 0.0
		state["pending"] = ""
		state["priority"] = 0
	_update_subtitle(_misha, state)
	var downed: int = _downed_count()
	if downed > int(state["downed"]):
		_queue_misha(MISHA_DOWNED_LINE, 80)
	state["downed"] = downed
	var kneeling: bool = bool(_misha.call("_kneeling"))
	if kneeling and not bool(state["kneeling"]):
		_queue_misha(MISHA_RESCUE_LINE, 90)
	state["kneeling"] = kneeling
	var growth: int = MishaState.level()
	if growth > int(state["growth"]) and growth <= MISHA_GROWTH_LINES.size():
		_queue_misha(MISHA_GROWTH_LINES[growth - 1], 85)
	state["growth"] = growth
	if sense and float(state["flavor_left"]) <= 0.0 and float(state["cooldown"]) <= 0.0 and _global_cooldown <= 0.0 and str(state["pending"]).is_empty() and _enemy_near(_misha):
		var line: int = int(state["line"])
		_queue_misha(MISHA_BATTLE_LINES[line % MISHA_BATTLE_LINES.size()], 10)
		state["line"] = line + 1
	if not str(state["pending"]).is_empty() and float(state["cooldown"]) <= 0.0 and _global_cooldown <= 0.0:
		_show_line(_misha, str(state["pending"]), int(state["priority"]))

## 排入米莎的台词，规则与队员相同：只留最新且优先级最高的一句。
func _queue_misha(line: String, priority: int) -> void:
	if not _enabled or not is_instance_valid(_misha) or not _misha.visible or bool(_misha.call("is_carried")):
		return
	var state: Dictionary = _states[_misha.get_instance_id()]
	if priority >= int(state["priority"]):
		state["pending"] = line
		state["priority"] = priority
		state["expires"] = 4.0
		if priority >= 80:
			state["cooldown"] = 0.0

## 米莎离队后收掉她的字幕。
func _drop_misha() -> void:
	for key: Variant in _states.keys():
		var state: Dictionary = _states[key]
		if state.has("kneeling"):
			(state["label"] as Label).queue_free()
			_states.erase(key)
	_misha = null

## 当前倒地的队员数。
func _downed_count() -> int:
	var count: int = 0
	for member: Node2D in _members:
		if is_instance_valid(member) and member.get("is_downed") == true:
			count += 1
	return count

## 这个位置附近是否有活着的敌人。
func _enemy_near(unit: Node2D) -> bool:
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Node2D = node as Node2D
		if enemy != null and enemy.get("is_dead") != true and enemy.is_visible_in_tree() and unit.global_position.distance_squared_to(enemy.global_position) <= MISHA_BATTLE_RANGE * MISHA_BATTLE_RANGE:
			return true
	return false

## 角色进攻语气独立；碎骨四句专属在真实攻击起手时抽取，米莎在身边时第一句换成跟着我。
func _attack_line(member: Node2D, index: int) -> String:
	if member.get("role_id") == "skullshatterer":
		var line: String = SKULL_LINES[_rng.randi_range(0, SKULL_LINES.size() - 1)]
		return SKULL_MISHA_LINE if line == SKULL_LINES[0] and is_instance_valid(_misha) and not bool(_misha.call("is_carried")) else line
	return _kingslayer_attack_line() if member.get("role_id") == "kingslayer" else W_LINES[[1, 2, 3, 5][index % 4]]

## 特殊战斗事件按角色选台词，碎骨不借用W的喊话。
func _role_event_line(member: Node2D, w_line: String, king_line: String, skull_index: int) -> String:
	if member.get("role_id") == "skullshatterer":
		return SKULL_LINES[skull_index]
	return king_line if member.get("role_id") == "kingslayer" else w_line

## 三句普通进攻台词各占三分之一。
func _kingslayer_attack_line() -> String:
	return KINGSLAYER_LINES[[0, 4, 1][_rng.randi_range(0, 2)]]

## 状态强化每次成功拾取立即回应；其他道具只概率排入正常事件冷却。
func _on_pickup_received(display_name: String, member_ref: WeakRef) -> void:
	var member: Node2D = member_ref.get_ref() as Node2D
	if not _enabled or not is_instance_valid(member) or not _states.has(member.get_instance_id()) or bool(member.get("is_downed")) or str(member.get("role_id")) not in ["w", "kingslayer", "skullshatterer"]:
		return
	var pickup_name: String = display_name.trim_prefix(str(member.call("get_pickup_actor_name")) + "：")
	if pickup_name.begins_with("状态强化"):
		for state: Dictionary in _states.values():
			state["life"] = 0.0
			(state["label"] as Label).hide()
		_show_line(member, _role_event_line(member, W_LINES[4], KINGSLAYER_LINES[2], 2), 100)
	elif pickup_name.begins_with("扳机过载") and _rng.randf() < pickup_bark_chance:
		_queue_line(member, _role_event_line(member, W_LINES[3], KINGSLAYER_LINES[1], 3), 80)
	elif pickup_name.begins_with("穿甲弹") and _rng.randf() < pickup_bark_chance:
		_queue_line(member, _role_event_line(member, W_LINES[2], KINGSLAYER_LINES[4], 1), 80)

## 紧急喊话：清掉其余字幕立即显示，不等冷却。
func shout(member: Node2D, line: String) -> void:
	if not _enabled or not is_instance_valid(member) or not _states.has(member.get_instance_id()):
		return
	for state: Dictionary in _states.values():
		state["life"] = 0.0
		(state["label"] as Label).hide()
	_show_line(member, line, 100)

## 统一字幕展示与冷却；形态拾取是唯一即时保证的例外。
func _show_line(member: Node2D, line: String, priority: int) -> void:
	var state: Dictionary = _states[member.get_instance_id()]
	(state["label"] as Label).text = line
	state["life"] = SUBTITLE_SECONDS
	state["since_spoken"] = 0.0
	if priority == 10:
		state["flavor_left"] = 44.0
	if member.get("role_id") == "kingslayer" and line == KINGSLAYER_LINES[3]:
		state["warning_left"] = KINGSLAYER_WARNING_INTERVAL
	state["cooldown"] = EVENT_COOLDOWN if priority >= 40 else BARK_COOLDOWN
	_global_cooldown = GLOBAL_COOLDOWN
	state["pending"] = ""
	state["priority"] = 0
	_update_subtitle(member, state)

## 头顶位置由角色真实画布变换投影，靠窗口边缘时限制字幕位置。
func _update_subtitle(member: Node2D, state: Dictionary) -> void:
	var label: Label = state["label"] as Label
	var life: float = float(state["life"])
	label.visible = life > 0.0
	if life <= 0.0:
		return
	label.size = label.get_minimum_size()
	var point: Vector2 = member.get_global_transform_with_canvas().origin
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var head_offset: float = 24.0 * member.get_global_transform_with_canvas().get_scale().y
	label.position = Vector2(clampf(point.x - label.size.x * 0.5, 4.0, maxf(4.0, viewport_size.x - label.size.x - 4.0)), clampf(point.y - head_offset - label.size.y, 4.0, maxf(4.0, viewport_size.y - label.size.y - 4.0))).round()
	label.modulate.a = minf(1.0, life / 0.5)

## 危险喊话只检查实际将爆炸的敌人、落点与可命中的弹道。
func _near_danger(member: Node2D) -> bool:
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy != null and enemy.is_exploding and enemy.config != null and member.global_position.distance_to(enemy.global_position) <= enemy.config.explode_radius + 8.0:
			return true
	for node: Node in get_tree().get_nodes_in_group(&"floor2_hazard"):
		var hazard: Floor2Telegraph = node as Floor2Telegraph
		if hazard != null and hazard.damage > 0 and hazard._remaining <= 0.6 and hazard._contains_target(member.global_position):
			return true
	return _danger_in_children(get_tree().current_scene, member)

## 弹丸和庞贝炸弹可能嵌套在敌人或容器下，按现有真实节点检测。
func _danger_in_children(node: Node, member: Node2D) -> bool:
	if node == null or node.is_queued_for_deletion():
		return false
	if node is BombMarker:
		var bomb: BombMarker = node as BombMarker
		if not bomb._exploded and bomb.damage > 0 and bomb._timer <= 0.6 and member.global_position.distance_to(bomb.global_position) <= bomb.blast_radius + 6.0:
			return true
	elif node is RangedBullet or node is BossBullet:
		var heading: Vector2 = node.get("direction")
		var speed: float = float(node.get("speed"))
		var relative: Vector2 = (node as Node2D).global_position - member.global_position
		var velocity: Vector2 = heading * speed
		var time: float = clampf(-relative.dot(velocity) / maxf(velocity.length_squared(), 1.0), 0.0, 0.45)
		if (relative + velocity * time).length() < 14.0:
			var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create((node as Node2D).global_position, member.global_position, 1)
			if member.get_world_2d().direct_space_state.intersect_ray(query).is_empty():
				return true
	for child: Node in node.get_children():
		if _danger_in_children(child, member):
			return true
	return false
