## ===== 博士关底战斗模式指令。与原调度共用时钟、资源、门权、空降检查 =====
extends Node2D

const COUNTERS: Dictionary = {
	"ally": ["Q", "A", "eyjafjalla"], "platform": ["A", "J", "W", "exusiai"],
	"melee": ["A", "W", "J", "R"], "spell": ["G", "K", "angelina"],
	"physical": ["G", "C", "hoshiguma"], "blast": ["P", "R", "D"]
}
var doctor: Node ## 所有部署由原控制器提交。
var ledger: DoctorLedger
var held: int = 0 ## 唯一真实费用预留。
var held_gate: String = ""
var held_until: float = 0.0
var next_reserve: float = 45.0
var next_jam: float = 55.0
var jammer: Node2D
var orders_end: float = -INF
var final_sent: bool = false
var previous_hp: int = 100
var requests: int = 0
var relocation: Dictionary = {}
var history: Array[Dictionary] = [] ## 按整秒汇总，不保留角色引用。
var focus: Dictionary = {}
var next_attempt: float = 0.0

## 只在战斗模式博士关底开启实伤采样。
func setup(controller: Node) -> void:
	doctor = controller
	ledger = controller.get("ledger") as DoctorLedger
	add_to_group(&"doctor_damage_watch")
	z_index = 12

## 每次有效伤害仅归入一种来源，避免混合流派多次计权。
func record_hit(amount: float, source: Player, kind: StringName, ally: bool) -> void:
	if not ally and not is_instance_valid(source):
		return
	var key: String = "physical"
	if ally:
		key = "ally"
	elif source.get("is_elevated") == true:
		key = "platform"
	elif kind == &"explosion":
		key = "blast"
	elif kind == &"spell":
		key = "spell"
	elif str(source.get("role_id")) == "kingslayer" or kind == &"melee":
		key = "melee"
	var second: int = floori(ledger.time)
	if history.is_empty() or history.back()["time"] != second:
		history.append({"time": second})
	var bucket: Dictionary = history.back()
	bucket[key] = float(bucket.get(key, 0)) + amount

## 在已有构筑画像基础上做小幅偏置，不能跳过配兵资格和价格。
func _update_weights() -> void:
	while not history.is_empty() and ledger.time - float(history.front()["time"]) >= 30.0:
		history.pop_front()
	var profile: DoctorProfile = doctor.get("profile") as DoctorProfile
	profile.counter_weights.clear()
	var total: float = 0
	for key: String in COUNTERS:
		var damage: float = 0.0
		for bucket: Dictionary in history:
			damage += float(bucket.get(key, 0.0))
		total += damage
		for id: String in COUNTERS[key]:
			profile.counter_weights[id] = float(profile.counter_weights.get(id, 0.0)) + damage
	for id: String in profile.counter_weights:
		profile.counter_weights[id] *= 0.9 / maxf(20.0, total)

## 占门事件只记一次，跨过两条线时分两轮调动。
func gate_lost(id: String) -> void:
	if held != 0 and id == held_gate:
		var slot: String = str(ledger.reservations.get(held, {}).get("slot_id",""))
		var plan: Dictionary = {"type":"recapture","gate":id,"order":"recapture","target":global_position}
		if not slot.is_empty() and not quiet():
			var point: Vector2 = doctor.call("_landing_for", slot, plan, Vector2.ZERO, [] as Array[Vector2])
			if point.is_finite() and doctor.call("_start_job", slot, plan, point, global_position, held):
				held = 0
		_cancel_hold()
	for threshold: int in [70, 40]:
		if previous_hp > threshold and ledger.hp <= threshold:
			requests += 1
	previous_hp = ledger.hp
	if orders_end < 0.0 and ledger.hp <= 40:
		orders_end = ledger.time + 30.0
		for slot: Dictionary in ledger.slots:
			if slot["state"] == DoctorLedger.COOLDOWN and not ledger.roster.has_role(slot["definition_id"],"boss"):
				slot["cooldown_left"] = float(slot["cooldown_left"]) * 0.75
		doctor.set("plan", {})

## 最终指令结束后的十秒不发新部署；已飞出的虚影仍按原合约落地。
func quiet() -> bool:
	return ledger.time >= orders_end and ledger.time < orders_end + 10.0

## 账本先推进；额外回费只取本帧与指令窗口相交的部分。
func advance(delta: float) -> bool:
	var gain: float = minf(ledger.time, orders_end) - maxf(ledger.time - delta, orders_end - 30.0)
	if gain > 0 and is_finite(gain):
		ledger.add_cost(gain * 0.5, "final_order")
	if held != 0 and (ledger.time >= held_until or quiet()):
		_cancel_hold()
	if not relocation.is_empty():
		_update_move(delta)
	if held != 0:
		queue_redraw()
	return quiet()

## 选择我军接触最多、占领进度最高的门，最终指令优先尚未造成扣血的目标。
func assess(snapshot: Dictionary) -> void:
	_update_weights()
	focus = {}
	var best: float = -INF
	for gate: Dictionary in snapshot["gates"]:
		if gate["captured"]:
			continue
		var score: float = 6.0 * float(gate["progress"]) + float(gate["friendly_near"]) - float(gate["doctor_near"])
		if ledger.time < orders_end and not ledger.first_captures.has(gate["id"]):
			score += 8.0
		if score > best:
			focus = gate
			best = score
	if focus.is_empty():
		return
	if ledger.time >= next_jam:
		_drop_jammer()
	if ledger.time >= next_reserve and held == 0 and ledger.time >= orders_end:
		_reserve()
	if requests > 0 and relocation.is_empty() and ledger.time >= next_attempt:
		_start_move()
	if ledger.time < orders_end and not final_sent:
		_counterattack()

## 优先守住尚未失守的门。保留原战术评分和合法候选过滤。
func prioritize(plans: Array[Dictionary]) -> void:
	if ledger.time >= orders_end:
		return
	for candidate: Dictionary in plans:
		var gate: String = str(candidate.get("gate", ""))
		if not gate.is_empty() and not ledger.first_captures.has(gate):
			candidate["score"] = float(candidate["score"]) + 0.38

## 最终反击只成功部署一次集团；钱不够时允许原调度继续工作。
func _counterattack() -> void:
	var target: Vector2 = focus["point"]
	var current: Dictionary = {"type":"counter","order":"attack","gate":focus["id"],"target":target}
	for state: Dictionary in ledger.slots:
		var slot: String = state["slot_id"]
		if not ledger.roster.has_role(state["definition_id"],"boss") or not ledger.reserve_block(slot).is_empty():
			continue
		var point: Vector2 = doctor.call("_landing_for", slot, current, Vector2.ZERO, [] as Array[Vector2])
		if point.is_finite() and doctor.call("_start_job", slot, current, point, target):
			final_sent = true
			break
	if not has_meta(&"rallied"):
		set_meta(&"rallied", true)
		for id: int in doctor.get("_units"):
			var unit: Chapter4Unit = doctor.call("_unit", id)
			if _movable(unit, id):
				doctor.call("_set_order", unit, "attack", focus["id"], target)

## 提前锁定一支正常可用的低费队，预留不涨价，只有真正落地才会扣款。
func _reserve() -> void:
	for state: Dictionary in ledger.slots:
		if state["definition_id"] not in ["P","R","G"]:
			continue
		held = ledger.reserve(state["slot_id"], 0, focus["point"], 15.0)
		if held != 0:
			held_gate = focus["id"]
			held_until = ledger.time + 15.0
			next_reserve = ledger.time + 60.0
			global_position = focus["point"]
			add_to_group(&"offscreen_alert")
			queue_redraw()
			return

## 过期、战斗结束或无法着陆都会完整退款。
func _cancel_hold() -> void:
	if held != 0:
		ledger.cancel(held, "standby")
	held = 0
	held_gate = ""
	if is_in_group(&"offscreen_alert"):
		remove_from_group(&"offscreen_alert")
	queue_redraw()

## 蓝门覆盖层和占领条也占用画面，塔身及血条必须在门标之外。
func _clear_of_gates(point: Vector2) -> bool:
	for door: Chapter4Door in doctor.get("_battle").get("doors"):
		if door.initial_blue and point.distance_to(door.global_position) < 48.0:
			return false
	return true

## 在援军行军线上找开放空格；缺少有效目标时延后，不强塞在出生保护区。
func _drop_jammer() -> void:
	next_jam = ledger.time + 2.0
	var placement: DoctorPlacement = doctor.get("placement") as DoctorPlacement
	for node: Node in get_tree().get_nodes_in_group(&"chapter4_support"):
		var ally: Chapter4Actor = node as Chapter4Actor
		if not preload("res://scene/chapter5/doctor_jammer.gd").eligible(ally):
			continue
		for point: Vector2 in placement.near(ally.global_position, 32, 90, 10):
			if _clear_of_gates(point) and placement.final_check(point, 1, false, false, ally.global_position).is_empty():
				jammer = preload("res://scene/chapter5/doctor_jammer.gd").new()
				get_parent().add_child(jammer)
				jammer.global_position = point
				next_jam = ledger.time + 55.0
				return

## 只调动尚未击溃、可完整落位的在役普通编队，不搬运执旗手或正在施法的集团。
func _movable(unit: Chapter4Unit, id: int) -> bool:
	var info: Dictionary = ledger.formations.get(id, {})
	return is_instance_valid(unit) and not unit.is_queued_for_deletion() and not info.get("routed",true) and info.get("definition_id","") != "flag" and not unit is Chapter5BossUnit

## 复用原空降虚影，落点前保持实体在原地作战，避免搬运期间凭空免伤。
func _start_move() -> void:
	next_attempt = ledger.time + 3.0
	var best: float = 180.0
	var chosen: Chapter4Unit
	var goal: Vector2 = focus["point"]
	for id: int in doctor.get("_units"):
		var unit: Chapter4Unit = doctor.call("_unit", id)
		if not _movable(unit, id):
			continue
		var distance: float = unit.center().distance_to(goal)
		if distance > best and not unit.alive_members().is_empty():
			best = distance
			chosen = unit
	if not is_instance_valid(chosen):
		return
	var key: int = chosen.get_instance_id()
	var info: Dictionary = ledger.formations[key]
	var current: Dictionary = {"type":"save_gate","target":goal}
	var point: Vector2 = doctor.call("_landing_for", info["slot_id"], current, Vector2.ZERO, [] as Array[Vector2])
	if not point.is_finite():
		return
	var figures: Array[Dictionary] = []
	var positions: Dictionary = {}
	for member: Enemy in chosen.alive_members():
		var actor: Chapter4Actor = member as Chapter4Actor
		if actor == null or actor.on_platform:
			return
		var index: int = figures.size()
		var offset: Vector2 = Vector2((index % 3 - 1) * 16, (floori(index / 3.0) - 1) * 16)
		positions[member.get_instance_id()] = point + offset
		figures.append({"face": doctor.get("hud").call("actor_texture", actor.actor_data.actor_id), "height":24.0, "offset":offset})
	var ghost: Node2D = doctor.call("relocation_marker", figures, chosen.center(), point)
	relocation = {"id":key, "gate":focus["id"], "goal":goal, "point":point, "positions":positions, "ghost":ghost}

## 以原实例重新落位，保留血量、攻击计时与账本。逐人复验失败就原地回滚。
func _update_move(delta: float) -> void:
	var ghost: Node2D = relocation["ghost"] as Node2D
	ghost.set("left", float(ghost.get("left")) - delta)
	if float(ghost.get("left")) > 0:
		return
	ghost.queue_free()
	var task: Dictionary = relocation
	relocation = {}
	var id: int = task["id"]
	var unit: Chapter4Unit = doctor.call("_unit", id)
	if not _movable(unit, id):
		return
	var placement: DoctorPlacement = doctor.get("placement") as DoctorPlacement
	var members: Array[Enemy] = unit.alive_members()
	if members.is_empty() or not placement.final_check(task["point"],members.size(),false,false,task["goal"]).is_empty():
		return
	var old: Array[Vector2] = []
	for member: Enemy in members:
		if member.on_platform or not task["positions"].has(member.get_instance_id()):
			return
		old.append(member.global_position)
	for member: Enemy in members:
		member.global_position = task["positions"][member.get_instance_id()]
	if not placement.members_check(members).is_empty():
		for i: int in members.size():
			members[i].global_position = old[i]
		return
	unit.anchor_position = task["point"]
	unit.set_tactical_route(PackedVector2Array(), "hold_key")
	unit.set("_path_left", 0.0)
	for member: Enemy in members:
		member.call("_reset_navigation_route")
		member.velocity = Vector2.ZERO
		member.reset_physics_interpolation()
		var sprite: AnimatedSprite2D = member.animated_sprite
		var rest: Vector2 = sprite.position
		sprite.position.y -= 10.0
		sprite.create_tween().tween_property(sprite, "position", rest, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	doctor.call("_set_order",unit,"attack",task["gate"],task["goal"])
	requests -= 1

## 胜利、退场和重试不遗留预留、虚影或干扰状态。
func finish() -> void:
	_cancel_hold()
	if is_instance_valid(jammer):
		jammer.call("_clear")
		jammer.queue_free()
	if not relocation.is_empty() and is_instance_valid(relocation["ghost"]):
		relocation["ghost"].queue_free()
	if is_in_group(&"doctor_damage_watch"):
		remove_from_group(&"doctor_damage_watch")
	queue_free()

## 三重电波、收缩时间环和四角准星表示已预留的蓝门。
func _draw() -> void:
	if held == 0:
		return
	var tint: Color = Color("58caff")
	var p: Vector2 = Vector2(0,-29)
	draw_circle(p,12,Color("112841"))
	draw_arc(p,11,-PI/2,TAU*clampf((held_until-ledger.time)/15,0,1)-PI/2,36,tint,2)
	draw_circle(p+Vector2(0,2),2,Color.WHITE)
	for i: int in range(2):
		draw_arc(p+Vector2(0,2),5+i*3,-2.35,-0.79,6,tint,1.5)
	for i: int in range(4):
		var a: float = i*PI/2 + PI/4
		draw_arc(Vector2.ZERO,22+sin(ledger.time*5)*2,a-0.30,a+0.30,6,tint,2)
