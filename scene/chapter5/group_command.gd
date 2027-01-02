## ===== 六种集团指令与高难合击：占用现存护卫，不生成额外编制 =====
extends Node2D

const COOLDOWN: Dictionary = {"chen":20.0,"hoshiguma":22.0,"exusiai":20.0,"texas":18.0,"eyjafjalla":22.0,"angelina":22.0}
const DURATION: Dictionary = {"chen":2.1,"hoshiguma":6.0,"exusiai":3.0,"texas":3.5,"eyjafjalla":3.3,"angelina":6.0,"delivery":2.2,"orbit":5.8,"pair":8.0}
const PROJECTILE: Script = preload("res://scene/chapter5/operator_boss_projectile.gd")
const SHELL: Script = preload("res://scene/chapter4/chapter4_shell.gd")
const TINT: Dictionary = {"chen":"ff816e","hoshiguma":"54eab9","exusiai":"ffbc65","texas":"ffe372","eyjafjalla":"f586f1","angelina":"67f5ea","delivery":"ffbf54","orbit":"eb87ef","pair":"ffffff"}
var squad: Chapter4Unit
var boss: Enemy
var role: String
var room: Node2D
var action: String = ""
var elapsed: float = 0.0
var ready_in: float = 7.0
var retry: float = 0.0
var partner: Enemy
var victim: Node2D
var axis: Vector2
var cross: Vector2
var start: Vector2
var slots: Dictionary = {} ## 落地时冻结，伤亡不挤占邻兵的射击槽。
var disabled: Dictionary = {} ## 术师蓄力中受控即失去本轮资格。
var phase: int = 0
var paths: Array[Vector2] = [] ## 实时显示与队友预判共用的一对对起终点。
var vents: Array[WeakRef] = []
var casts: int = 0

## 仅五层完整集团创建此节点，房内多队通过独占标记错开施法。
func setup(unit: Chapter4Unit, id: String) -> void:
	squad = unit
	room = unit.get_parent() as Node2D
	boss = unit.get("boss") as Enemy
	role = id
	top_level = true
	z_index = 7
	var counts: Dictionary = {}
	for guard: Chapter4Actor in _guards():
		var kind: String = guard.actor_data.actor_id
		if role == "eyjafjalla":
			kind = "caster"
		var n: int = counts.get(kind, 0)
		slots[guard.get_instance_id()] = n
		counts[kind] = n + 1

## 只使用存活护卫，已倒下或撤场的弱引用不进入下一轮。
func _guards() -> Array[Chapter4Actor]:
	var list: Array[Chapter4Actor] = []
	for member: Enemy in squad.alive_members():
		if member is Chapter4Actor:
			list.append(member as Chapter4Actor)
	return list

## 集团在空降动画与单人技能期间让出攻击时机。
func _free_actor(actor: Enemy) -> bool:
	if not is_instance_valid(actor) or actor.is_dead or actor.is_queued_for_deletion() or not actor.is_physics_processing() or actor.status.is_stunned() or actor.is_attack_suppressed():
		return false
	if actor.has_method("can_begin_tech"):
		return actor.call("can_begin_tech")
	return not actor.get_meta(&"battle_formation", false) and not actor.call("_personal_busy")

## 锁定附近可见玩家，保留远程站位限制。
func _target() -> Node2D:
	var nearest: Node2D
	var best: float = 242.0
	for node: Node in get_tree().get_nodes_in_group(&"player"):
		var actor: Node2D = node as Node2D
		if not is_instance_valid(actor) or actor.get("is_downed") == true or actor.get("is_dead") == true or not boss.call("_can_target", actor):
			continue
		if role in ["texas","chen","hoshiguma"] and actor.get("is_elevated") == true:
			continue
		var distance: float = boss.global_position.distance_to(actor.global_position)
		if distance < best:
			best = distance
			nearest = actor
	return nearest

## 集团指令与合击共享一把房间锁，固定时间步驱动，不留下脱离战斗的协程。
func _physics_process(delta: float) -> void:
	if not is_instance_valid(boss) or boss.is_dead or boss.is_queued_for_deletion():
		_finish()
		queue_free()
		return
	if action != "":
		_step(delta)
		return
	ready_in -= delta
	retry -= delta
	if retry > 0 or not boss.is_physics_processing():
		return
	retry = 0.24
	if room.has_meta(&"group_cast") or not _free_actor(boss):
		return
	var target: Node2D = _target()
	if target == null:
		return
	if squad.has_meta(&"chapter5_boss_drop") and not room.has_meta(&"battle_pair_used") and _try_pair(target):
		return
	if ready_in <= 0 and _has_team():
		_begin(role, target)

## 对应兵种全部阵亡时不再发动。
func _has_team() -> bool:
	for guard: Chapter4Actor in _guards():
		var id: String = guard.actor_data.actor_id
		if role == "texas" and id != "c5_hound_elite" or role == "exusiai" and not id.contains("sniper") or role == "angelina" and id != "yaoguai":
			continue
		if not guard.status.is_stunned():
			return true
	return false

## 仅固定空降的双人高难图触发一次；博士部署、本体阵亡或搭档还在空中时不触发。
func _try_pair(target: Node2D) -> bool:
	var match_id: String = {"chen":"hoshiguma","texas":"exusiai","angelina":"eyjafjalla"}.get(role, "")
	if match_id.is_empty():
		return false
	for node: Node in get_tree().get_nodes_in_group(&"chapter5_aura_source"):
		if node.get_meta(&"chapter5_boss_id","") != "enemy_" + match_id or node.get_parent().get_parent() != room or not node.get_parent().has_meta(&"chapter5_boss_drop"):
			continue
		var mate: Enemy = node as Enemy
		if not _free_actor(mate) or mate.global_position.distance_to(boss.global_position) > 280:
			continue
		if role == "chen" and not boss.call("try_pair_strike", mate):
			continue
		if role == "angelina":
			vents.clear()
			for vent: Variant in mate.get("tactics").get("vents"):
				if is_instance_valid(vent) and not vent.is_dead and vent.global_position.distance_to(target.global_position) < 202:
					vents.append(weakref(vent))
			if vents.is_empty():
				continue
		partner = mate
		_begin({"texas":"delivery","chen":"pair","angelina":"orbit"}[role], target)
		room.set_meta(&"battle_pair_used", true)
		return true
	return false

## 起手时冻结落点、朝向与点名，移动中不偷偷修正弹道。
func _begin(kind: String, target: Node2D) -> void:
	action = kind
	elapsed = 0
	phase = 0
	casts += 1
	victim = target
	start = boss.global_position
	global_position = target.global_position
	axis = start.direction_to(global_position)
	if axis.is_zero_approx():
		axis = Vector2.RIGHT
	cross = axis.orthogonal()
	room.set_meta(&"group_cast", get_instance_id())
	if kind == "pair":
		return
	boss.set_meta(&"battle_formation", true)
	if is_instance_valid(partner):
		partner.set_meta(&"battle_formation", true)
	set_meta(&"battle_mark_id", target.get_instance_id())
	add_to_group(&"battle_warning")
	add_to_group(&"chapter3_hazard")
	queue_redraw()

## 同一轮只执行一次对应动作，控制中断会撤掉尚未发生的连携。
func _step(delta: float) -> void:
	elapsed += delta
	if action == "pair":
		if not boss.get_meta(&"battle_busy", false) or not is_instance_valid(partner) or partner.is_dead:
			_finish()
		return
	if boss.status.is_stunned() or boss.is_attack_suppressed() or action in ["delivery","orbit"] and (not is_instance_valid(partner) or partner.is_dead or partner.status.is_stunned() or partner.is_attack_suppressed()):
		_finish()
		return
	paths.clear()
	var guards: Array[Chapter4Actor] = _guards()
	match action:
		"chen": _siege(guards)
		"hoshiguma": _wall(guards)
		"exusiai": _barrage(guards)
		"texas": _pack(guards)
		"eyjafjalla": _resonance(guards)
		"angelina": _air(guards)
		"delivery": _delivery()
		"orbit": _orbit()
	queue_redraw()
	if elapsed >= float(DURATION[action]):
		_finish()

## 物理射线截短提示，实体子弹负责最终命中、反射与墙面判定。
func _trace(from: Vector2, to: Vector2) -> Vector2:
	var hit: Dictionary = get_world_2d().direct_space_state.intersect_ray(PhysicsRayQueryParameters2D.create(from, to, 1 | 16))
	var end: Vector2 = hit.get("position",to)
	paths.append_array([from, end])
	return end

## 沿用当前战场的弹体、伤害倍率与施法者归属。
func _fire(actor: Enemy, point: Vector2, style: StringName, amount: float, speed: float = 165.0) -> void:
	if actor.is_dead or actor.status.is_stunned() or actor.is_attack_suppressed():
		return
	var origin: Vector2 = actor.global_position
	var direction: Vector2 = origin.direction_to(point)
	if direction.is_zero_approx():
		direction = axis
	var bullet: RangedBullet = PROJECTILE.new()
	bullet.speed = speed
	bullet.call("configure",style,3.0 if style == &"sniper" else 4.0,300.0)
	bullet.set("shooter_ref",weakref(actor))
	bullet.setup(direction, amount)
	bullet.damage_kind = &"direct" if style == &"sniper" else &"spell"
	room.add_child(bullet)
	bullet.global_position = origin
	OperatorBossFx.burst(actor, &"muzzle_sniper" if style == &"sniper" else &"muzzle_fire", origin, direction, 0.1)

## 陈队步兵分进、警员齐射、迫击炮向后路落弹，最后一次本人接近。
func _siege(guards: Array[Chapter4Actor]) -> void:
	for guard: Chapter4Actor in guards:
		var index: int = slots[guard.get_instance_id()]
		var side: float = 1 if index % 2 == 0 else -1
		match guard.actor_data.actor_id:
			"police_melee":
				guard.set_meta(&"group_slot",global_position + cross * side * 38.0 + axis * (-18.0 if index < 2 else 18.0))
			"police_ranged":
				guard.set_meta(&"group_cease",true)
				if phase == 0:
					_trace(guard.global_position,global_position)
					if elapsed >= 0.95:
						_fire(guard,global_position,&"sniper",1.0)
			"c5_police_mortar":
				guard.set_meta(&"group_cease",true)
				if phase == 0 and elapsed >= 0.95 and not guard.status.is_stunned():
					var shell: Node2D = SHELL.new()
					shell.set("source",guard)
					shell.set("start",guard.global_position)
					shell.set("landing",global_position + axis * 38 + cross * side * 21)
					shell.set("damage",1.5)
					shell.set("blast_radius",23.0)
					room.add_child(shell)
	if phase == 0 and elapsed >= 0.95:
		phase = 1
	if phase == 1 and elapsed >= 1.5 and is_instance_valid(victim):
		phase = 2
		boss.set("_dash_cooldown",0.0)
		boss.call("_try_begin_dash",victim)

## 盾墙保留每名重装的原始编号。中间单位被击倒时留下真正空位。
func _wall(guards: Array[Chapter4Actor]) -> void:
	boss.set_meta(&"group_wall",axis)
	var center: Vector2 = boss.global_position
	for guard: Chapter4Actor in guards:
		var index: int = slots[guard.get_instance_id()]
		var side: float = 1 if index % 2 == 0 else -1
		var flank: bool = guard.actor_data.actor_id == "armored_car"
		guard.set_meta(&"group_slot",center + cross * side * (85 if flank else 29 if index < 2 else 54))
		guard.set_meta(&"group_wall",axis)

## 三轮横向扫射；每名狙击手负责一个稳定射道。
func _barrage(guards: Array[Chapter4Actor]) -> void:
	var fire: bool = phase < 3 and elapsed >= 1.0 + phase * 0.8
	for guard: Chapter4Actor in guards:
		if not guard.actor_data.actor_id.contains("sniper") or phase >= 3:
			continue
		guard.set_meta(&"group_cease",true)
		if guard.status.is_stunned():
			continue
		var index: int = slots[guard.get_instance_id()]
		var aim: Vector2 = global_position + cross * ((index - 1.5) * 24.0 + (phase - 1) * 14)
		_trace(guard.global_position,aim + guard.global_position.direction_to(aim)*38)
		if fire:
			_fire(guard,aim,&"sniper",1.0,200)
	if fire:
		phase += 1

## 两翼猎犬在同一时刻扑向冻结点，扑空者停顿，队长随后突进。
func _pack(guards: Array[Chapter4Actor]) -> void:
	for guard: Chapter4Actor in guards:
		if guard.actor_data.actor_id != "c5_hound_elite":
			continue
		var index: int = slots[guard.get_instance_id()]
		var side: float = 1 if index % 2 == 0 else -1
		guard.set_meta(&"group_cease",true)
		if elapsed < 2:
			guard.set_meta(&"group_slot",global_position + cross*side*52 + axis*(26 if index<2 else -26))
			_trace(guard.global_position,global_position)
		elif elapsed < 2.5:
			guard.set_meta(&"group_slot",global_position)
			guard.set_meta(&"group_dash",true)
			if not disabled.has(guard.get_instance_id()):
				for actor: Node in get_tree().get_nodes_in_group(&"player"):
					if actor.get("is_elevated") == true or actor.get("is_downed") == true or not actor is Player or guard.status.is_stunned():
						continue
					if guard.global_position.distance_to(actor.global_position) <= 14 and guard.call("_line_clear",actor.global_position):
						actor.receive_attack(1.5,&"melee",guard)
						disabled[guard.get_instance_id()] = true
						OperatorBossFx.burst(guard,&"hit_sniper",actor.global_position,axis,0.14)
						break
		else:
			guard.remove_meta(&"group_dash")
			if not disabled.has(guard.get_instance_id()):
				guard.set_meta(&"group_slot",guard.global_position)
			else:
				guard.remove_meta(&"group_slot")
	if phase == 0 and elapsed >= 2.4:
		phase = 1
		_rush()

## 施法受控即从本轮剔除；各自发射到锁定点两侧，避免八发堆在一点。
func _resonance(guards: Array[Chapter4Actor]) -> void:
	for guard: Chapter4Actor in guards:
		var i: int = slots[guard.get_instance_id()]
		guard.set_meta(&"group_cease",true)
		if guard.status.is_stunned() or guard.is_attack_suppressed():
			disabled[guard.get_instance_id()] = true
		if disabled.has(guard.get_instance_id()) or phase > 0:
			continue
		var aim: Vector2 = global_position + cross * ((i - 3.5) * 11)
		_trace(guard.global_position,aim)
		if elapsed >= 3:
			_fire(guard,aim,&"fire",1.5,130)
	if elapsed >= 3:
		phase = 1

## 威龙分翼，妖怪由各自槽位进入环形，集中向引力中心发射。
func _air(guards: Array[Chapter4Actor]) -> void:
	if phase == 0 and elapsed >= 1.0:
		boss.call("formation_singularity",global_position)
		phase = 1
	for guard: Chapter4Actor in guards:
		var index: int = slots[guard.get_instance_id()]
		if guard.actor_data.actor_id != "yaoguai":
			guard.set_meta(&"group_slot",boss.global_position + cross * (86 if index == 0 else -86))
			continue
		guard.set_meta(&"group_slot",boss.global_position + Vector2.from_angle(index*TAU/8 + elapsed*0.7)*60)
		guard.set_meta(&"group_cease",true)
		if phase == 1 and elapsed >= 2.0:
			_trace(guard.global_position,global_position)
			if elapsed >= 3.1:
				_fire(guard,global_position,&"wind",1.0,134)
	if phase == 1 and elapsed >= 3.1:
		phase = 2

## 剑士沿预告方向使用自身碰撞和既有冲刺步进。
func _rush() -> void:
	var direction: Vector2 = boss.global_position.direction_to(global_position)
	boss.set("_dash_direction",direction if not direction.is_zero_approx() else axis)
	boss.set("_dash_left",boss.get("data").get("dash_seconds"))

## 特别派送：沿剑士冲过的实际痕迹从搭档位置扫射，预告后逐段发射。
func _delivery() -> void:
	if phase == 0 and elapsed < 0.7:
		_trace(start,global_position)
		return
	if phase == 0:
		_rush()
		phase = 1
	if phase == 1 and elapsed >= 1.0:
		global_position = boss.global_position
		phase = 2
	if phase >= 2 and phase < 7:
		var p: Vector2 = start.lerp(global_position,(phase-2)*0.25)
		_trace(partner.global_position,p)
		if elapsed >= 1.35 + (phase-2)*0.14:
			_fire(partner,p,&"sniper",1.5,215)
			phase += 1

## 熔岩星环：只调用存活火山口，实际火球被同一套引力场偏转。
func _orbit() -> void:
	if phase == 0 and elapsed >= 0.8:
		boss.call("formation_singularity",global_position)
		phase = 1
	if phase != 1:
		return
	for ref: WeakRef in vents:
		var vent: Enemy = ref.get_ref() as Enemy
		if not is_instance_valid(vent) or vent.is_dead or vent.is_queued_for_deletion():
			continue
		for sign_value: float in [-1.0, 1.0]:
			var aim: Vector2 = global_position + vent.global_position.direction_to(global_position).orthogonal()*sign_value*28
			_trace(vent.global_position,aim)
			if elapsed >= 2.0:
				_fire(vent,aim,&"fire",1.5,90)
	if elapsed >= 2.0:
		phase = 2

## 释放所有槽位、点名和临时减伤，阵亡时残队立即恢复普通逻辑。
func _finish() -> void:
	if action.is_empty():
		return
	if is_instance_valid(room) and room.get_meta(&"group_cast",0) == get_instance_id():
		room.remove_meta(&"group_cast")
	if is_instance_valid(squad):
		for member: Variant in squad.members:
			if is_instance_valid(member):
				for key: StringName in [&"group_wall",&"group_cease",&"group_slot",&"group_dash",&"battle_formation"]:
					member.remove_meta(key)
	if is_instance_valid(partner):
		partner.remove_meta(&"battle_formation")
	partner = null
	ready_in = COOLDOWN[role]
	disabled.clear()
	paths.clear()
	vents.clear()
	action = ""
	remove_meta(&"battle_mark_id")
	for id: StringName in [&"battle_warning",&"chapter3_hazard"]:
		if is_in_group(id):
			remove_from_group(id)
	queue_redraw()

## 撤回、清场和换房时也要交还搭档与互斥锁。
func _exit_tree() -> void:
	_finish()

## 真实预警线同时用于队友的试走评分，不提前读取下一次瞄准。
func ai_danger_at(point: Vector2,motion: Vector2,horizon: float) -> float:
	var predicted: Vector2 = point + motion * minf(horizon,0.45)
	for i: int in range(0,paths.size(),2):
		if Geometry2D.get_closest_point_to_segment(predicted,paths[i],paths[i+1]).distance_squared_to(predicted) <= 100:
			return 1.0
	return 0.0

## 方向盾与格挡范围朝向一致；重装死亡时空槽不补绘。
func _draw_shield(actor: Node2D) -> void:
	var p: Vector2 = to_local(actor.global_position).round()
	var a: float = axis.angle()
	draw_arc(p,15,a-1.04,a+1.04,12,Color("123042"),5)
	draw_arc(p,15,a-1.04,a+1.04,12,Color("56eab4"),3)
	draw_arc(p,16,a-0.42,a+0.42,6,Color.WHITE,1)
	draw_polyline(PackedVector2Array([p+axis*18+cross*4,p+axis*23,p+axis*18-cross*4]),Color("8cffe8"),1.6)

## 集团预告：瞄准线、行进箭头、法术输送节点与倒计时边界。
func _draw() -> void:
	if action.is_empty() or action == "pair" or not is_instance_valid(boss) or boss.is_dead:
		return
	if action == "hoshiguma":
		_draw_shield(boss)
		for guard: Chapter4Actor in _guards():
			_draw_shield(guard)
		return
	var color: Color = Color(TINT[action])
	var period: float = float(DURATION[action])
	var ratio: float = clampf(elapsed/period,0,1)
	var caster: Vector2 = to_local(boss.global_position)
	draw_arc(caster,16,-PI/2,TAU*ratio-PI/2,24,color,2.0)
	if action == "exusiai":
		var bounds: PackedVector2Array = PackedVector2Array([-cross*58-axis*24,cross*58-axis*24,cross*58+axis*24,-cross*58+axis*24])
		draw_colored_polygon(bounds,Color(color,0.1))
		bounds.append(bounds[0])
		draw_polyline(bounds,Color("25223580"),3.0)
		draw_polyline(bounds,Color(color,0.96),1.0)
		var sweep: Vector2 = cross*(clampf(elapsed/2.6,0,1)*96-48)
		draw_line(sweep-axis*24,sweep+axis*24,Color.WHITE,1.2)
	elif action == "delivery":
		draw_line(to_local(start),Vector2.ZERO,Color(color,0.28),10)
		draw_line(to_local(start),Vector2.ZERO,color,2)
	else:
		for i: int in range(4):
			var angle: float = TAU*i/4+elapsed
			draw_arc(Vector2.ZERO,18.0-ratio*8,angle,angle+1,6,color,1.6)
	for i: int in range(0,paths.size(),2):
		var p: Vector2 = to_local(paths[i])
		var q: Vector2 = to_local(paths[i+1])
		draw_line(p,q,Color("23173355"),3.5)
		draw_line(p,q,Color(color,0.15),6)
		draw_dashed_line(p,q,Color(color,0.8),1,5)
		var dir: Vector2 = p.direction_to(q)
		var head: Vector2 = p.lerp(q,fposmod(elapsed*1.5,1))
		draw_polyline(PackedVector2Array([head-dir*5+dir.orthogonal()*3,head,head-dir*5-dir.orthogonal()*3]),Color.WHITE,1.3)
		if action == "eyjafjalla":
			draw_line(caster,p,Color(color,0.68),1.4)
			draw_circle(caster.lerp(p,fposmod(elapsed,1)),2.3,Color.WHITE)
			draw_arc(p,9,-PI/2,TAU*minf(1,elapsed/3)-PI/2,16,color,2)
