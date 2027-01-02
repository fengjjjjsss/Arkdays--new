## ===== 龙门指挥厅：七波、双Boss分段门控与有上限的额外援军 =====
extends Chapter4Battle
class_name Chapter4BossBattle

const ESCORT_SLOTS: Array[Vector2] = [Vector2(-26,6), Vector2(-14,26), Vector2(14,26), Vector2(26,6), Vector2(0,-28)]
const BOSS_DROPS: Script = preload("res://scene/items/collectible_boss_drops.gd") ## 专属藏品独立掉落，原有奖励保持。

var boss_rules: Chapter4BossRules = preload("res://resources/config/chapter4_boss_rules.tres")
var _intro_requested: bool = false ## 防止队伍初始化与重复调用并发开场。
var bosses: Array[Node] = [] ## 驻场Boss不占普通编队人数上限。
var shared_hp: float = 0.0 ## 最终两人只扣这一池。
var _pair_count: int = 0 ## 两条共血阈值依次消耗。
var _pair_delay: float = 0.0
var shared_active: bool = false ## 第七波开始后启用。
var final_defeated: bool = false ## 共享池归零，不能由占门代替。
var _planned: Array[Dictionary] = [] ## 固定波次的未发编队。
var _casts: Array[Dictionary] = [] ## 可取消的延迟夺门，不使用独立计时器。
var _spawn_left: float = 0.0 ## 每编队间隔，人数预算按个体计算。
var _extra_turn: bool = false ## 预定与额外队列交替，避免长期饿死其中一方。
var _boss_bar: ProgressBar = null ## 单一Boss或最终共享池的唯一血条。
var _boss_hud: BossHud = null ## 直接复用前三章血条的字体、尺寸、配色和低血闪烁。
var _platform_watch: RefCounted = preload("res://scene/chapter4/chapter4_platform_watch.gd").new() ## Continuous same-platform camping is timed per friendly actor.
var _boss_label: Label = null
var fight_seconds: float = 0.0 ## 陈／星熊整场交战用时（对白与暂停不计），专属藏品掉率按它结算。

## 复用地图、门与普通编队配置，房间负责终局胜利。
func configure(room: Node2D, door_list: Array[Chapter4Door], tier: String, seed_value: int, id: String = "") -> void:
	super.configure(room, door_list, tier, seed_value, id)
	_build_boss_hud()

## 标题与队伍就绪后才开始第一波。
func _start_next_wave() -> void:
	if completed or _current_wave_index >= 0 or _intro_requested:
		return
	_intro_requested = true
	if _room.get_node_or_null("Chapter4Finale") == null:
		_current_wave_index = 0
		enabled = true
		_load_wave()
		return
	enabled = false
	_begin_encounter.call_deferred()

## 队伍启动函数返回后再冻结对白，结束才生成第一波及陈。
func _begin_encounter() -> void:
	var finale: Node = _room.get_node_or_null("Chapter4Finale")
	if finale != null:
		await finale.call("play_intro")
	if not is_inside_tree() or not is_instance_valid(_room) or completed:
		return
	_current_wave_index = 0
	enabled = true
	_load_wave()

## 每波保存固定配兵；只在1、4、7波生成指定Boss。
func _load_wave() -> void:
	_planned.clear()
	for door: Chapter4Door in doors:
		door.pending_units.clear()
	if _current_wave_index >= room_waves.size():
		return
	var wave: Dictionary = room_waves[_current_wave_index]
	for gate_id: String in wave["gates"]:
		var templates: Array = wave["gates"][gate_id]
		for slot: int in range(templates.size()):
			_planned.append({"template":str(templates[slot]), "gate_id":gate_id, "roster":wave["rosters"][gate_id][slot], "seed":int(wave["seeds"][gate_id][slot])})
		var door: Chapter4Door = _door(gate_id)
		if door != null and not door.captured:
			door.pending_units.assign(templates)
	var ordered: Array[Dictionary] = []
	for slot: Dictionary in wave.get("deployment_order", []):
		var matches: Array[Dictionary] = []
		for entry: Dictionary in _planned:
			if entry["gate_id"] == str(slot["gate"]):
				matches.append(entry)
		if int(slot["index"]) < matches.size():
			ordered.append(matches[int(slot["index"])])
	if ordered.size() == _planned.size():
		_planned = ordered
	_spawn_left = boss_rules.wave_gap_seconds
	if _current_wave_index == 0:
		_spawn_boss("chen", 1, false)
	elif _current_wave_index == 3:
		_spawn_boss("hoshiguma", 1, false)
	elif _current_wave_index == 6:
		shared_active = true
		shared_hp = shared_max_hp()
		for door: Chapter4Door in doors:
			if door.initial_blue:
				door.restore_enemy_control()
		_planned.clear()
		for slot: Dictionary in wave["deployment_order"]:
			var gate_id: String = str(slot["gate"])
			var index: int = int(slot["index"])
			_planned.append({"template":str(wave["gates"][gate_id][index]), "gate_id":gate_id, "roster":wave["rosters"][gate_id][index], "seed":int(wave["seeds"][gate_id][index])})
		for door: Chapter4Door in doors:
			if door.initial_blue:
				door.pending_units.assign(wave["gates"].get(door.gate_id, []))
		_spawn_boss("chen", 2, true)
		if RunMode.is_battle():
			var actor: Node = bosses.back()
			actor.call("_spawn_drop", preload("res://resources/pickups/pickup_ally_heal.tres"), _room, Vector2(556, 430))
			actor.call("_spawn_drop", preload("res://resources/pickups/pickup_ally_shield.tres"), _room, Vector2(596, 430))
		_spawn_boss("hoshiguma", 2, true)
	if _current_wave_index in [2, 5]:
		for boss: Node in bosses:
			if _boss_alive(boss):
				boss.call("force_phase_two")
	wave_started.emit(_current_wave_index)
	_update_boss_hud()

## 生命值与抗性来自可编辑资源；场景路径走唯一出口。
func _spawn_boss(role: String, phase_value: int, use_shared: bool) -> void:
	var scene: PackedScene = load(EnemyPaths.scene_path("enemy_" + role)) as PackedScene
	var boss: Enemy = scene.instantiate() as Enemy
	boss.name = "Chen" if role == "chen" else "Hoshiguma"
	boss.config = boss.config.duplicate(true) as EnemyConfig
	boss.config.max_hp = roundi(boss_rules.chen_hp if role == "chen" else boss_rules.hoshi_hp)
	if RunMode.is_battle() and role == "hoshiguma" and not use_shared:
		boss.config.max_hp = 350
	boss.config.defense = boss_rules.chen_defense if role == "chen" else boss_rules.hoshi_defense
	boss.config.magic_resistance = boss_rules.chen_magic_resistance if role == "chen" else boss_rules.hoshi_magic_resistance
	_room.add_child(boss)
	boss.global_position = Vector2(536, 384) if role == "chen" else Vector2(616, 400)
	bosses.append(boss)
	boss.connect("defeated", _on_boss_defeated)
	boss.call("configure_boss", self, phase_value, use_shared)
	if use_shared:
		boss.current_hp = shared_hp
	elif phase_value == 1:
		_spawn_escort(boss, boss_rules.escort_initial_count, boss.global_position)

## 最终共享血池上限：配置值按危机等级缩放。
func shared_max_hp() -> float:
	return CrisisLevel.enemy_hp_pool(boss_rules.shared_hp)

## 支援和夺门沿用普通房；门锁与Boss技能仅本调度推进。
func step(delta: float) -> void:
	if not completed and enabled and _current_wave_index >= 0 and not get_tree().paused:
		var squad: Node = _room.get_node_or_null("MainlineSquad") if _room != null else null
		if squad == null or not bool(squad.get("cinematic")):
			fight_seconds += maxf(delta, 0.0)
	if completed:
		return
	_prune_units()
	_tick_escorts()
	for door: Chapter4Door in doors:
		door.advance_capture_locks(delta)
	_process_support_reinforcements(delta)
	for unit: Chapter4Unit in units:
		unit.goal_position = _route_goal(unit)
	_refresh_capture_requirements()
	_process_contacts(delta)
	_tick_casts(delta)
	if shared_active and not final_defeated and RunMode.is_battle():
		_tick_pair(delta)
	_tick_platform_execution(delta)
	_schedule_hostile_batch(delta)
	_update_boss_hud()
	objective_changed.emit()

## Chen never chases elevated targets, but executes uninterrupted same-platform camping.
func _tick_platform_execution(delta: float) -> void:
	var chen: Node2D = null
	for boss: Node in bosses:
		if _boss_alive(boss) and boss.get("boss_role") == "chen":
			chen = boss as Node2D
			break
	var ticking: bool = chen != null and chen.get("active") == true and chen.get("arrival_active") != true
	var expired: Array[Node2D] = _platform_watch.call("step", chen, delta, boss_rules.platform_execution_seconds, ticking)
	if chen == null:
		return
	var positions: Array[Vector2] = []
	var facings: Array[Vector2] = []
	for target: Node2D in expired:
		var position: Vector2 = target.global_position
		var facing_value: Variant = target.get("facing")
		if bool(preload("res://scene/chapter4/chapter4_platform_watch.gd").execute_target(target)):
			positions.append(position)
			facings.append(facing_value as Vector2 if facing_value is Vector2 else Vector2.DOWN)
	if not positions.is_empty():
		preload("res://scene/chapter4/chapter4_skill_flash.gd").spawn(chen, &"execution", positions, facings)

## 人数限制涵盖预定及额外编队；不会要求一整波同时装入场地。
func _schedule_hostile_batch(delta: float) -> void:
	if completed:
		return
	for index: int in range(_planned.size() - 1, -1, -1):
		var gate: Chapter4Door = _door(str(_planned[index]["gate_id"]))
		if gate == null or gate.captured:
			_planned.remove_at(index)
	_spawn_left = maxf(0.0, _spawn_left - delta)
	var live: int = live_hostile_count()
	if _spawn_left <= 0.0:
		var deployed: bool = false
		if _extra_turn or _planned.is_empty():
			deployed = _deploy_extra(live)
		if not deployed:
			deployed = _deploy_planned(live)
		if not deployed:
			deployed = _deploy_extra(live)
		if deployed:
			_extra_turn = not _extra_turn
			_spawn_left = boss_rules.final_unit_spacing_seconds if _current_wave_index == 6 else boss_rules.unit_spacing_seconds
			return
	if not _planned.is_empty() or live > 0 or not get_tree().get_nodes_in_group(&"chapter4_vehicle_wreck").is_empty():
		return
	if _extra_has_open_gate():
		return
	if _current_wave_index == 2 and _role_alive("chen"):
		return
	if _current_wave_index == 5 and _role_alive("hoshiguma"):
		return
	if _current_wave_index == 6:
		if final_defeated:
			finish("clear")
		return
	_current_wave_index += 1
	_load_wave()

## 波次个体人数；存活Boss的护卫使用独立五人上限，不阻塞普通波次。
func live_hostile_count() -> int:
	var count: int = 0
	for unit: Chapter4Unit in units:
		if is_instance_valid(unit) and unit.team == "enemy" and unit.escort_boss() == null:
			count += unit.alive_members().size()
	return count

## 最终波使用更低上限，完整编队只在有足够位置时入场。
func population_limit() -> int:
	return boss_rules.final_population_cap if _current_wave_index == 6 else boss_rules.population_cap

## 预定编队保留顺序及资源里的固定种子、职业。
func _deploy_planned(live: int) -> bool:
	if _planned.is_empty():
		return false
	var entry: Dictionary = _planned[0]
	var roster: Array = entry["roster"]
	if live + roster.size() > population_limit():
		return false
	var gate: Chapter4Door = _door(str(entry["gate_id"]))
	_planned.pop_front()
	_spawn_unit(str(entry["template"]), "enemy", gate.global_position + gate.spawn_offset, gate.gate_id, "", roster, int(entry["seed"]))
	if not gate.pending_units.is_empty():
		gate.pending_units.pop_front()
	return true

## 技能额外出兵也遵守门类型与同一个个体人数上限。
func _deploy_extra(live: int) -> bool:
	for index: int in range(counterattacks.size()):
		var entry: Dictionary = counterattacks[index]
		var templates: Array = entry["templates"]
		if templates.is_empty():
			continue
		var template: String = str(templates[0])
		var gate: Chapter4Door = _extra_gate(template, str(entry.get("gate_id", "")))
		var roster: Array = Chapter4UnitCatalog.roster(template, int(entry["seed"]))
		if gate == null or live + roster.size() > population_limit():
			continue
		_spawn_unit(template, "enemy", gate.global_position + gate.spawn_offset, gate.gate_id, str(entry.get("target_gate", "")), roster, int(entry["seed"]))
		templates.pop_front()
		if templates.is_empty():
			counterattacks.remove_at(index)
		return true
	return false

## 方阵/集团只从中央门出，小队只从巷战门出。
func _extra_gate(template: String, requested: String = "") -> Chapter4Door:
	var central: bool = not str(Chapter4UnitCatalog.template(template).get("category", "")).ends_with("squad")
	for gate: Chapter4Door in active_blue_doors():
		if (gate.gate_id == boss_rules.central_gate_id) == central and (requested.is_empty() or requested == gate.gate_id):
			return gate
	return null

## 无可出兵蓝门的队列不锁死波次，Boss夺门技能能重新提供出口。
func _extra_has_open_gate() -> bool:
	for entry: Dictionary in counterattacks:
		var templates: Array = entry["templates"]
		if not templates.is_empty() and _extra_gate(str(templates[0]), str(entry.get("gate_id", ""))) != null:
			return true
	return false

## 全占门只压制配兵；仍须击倒最终双Boss并清场。
func _on_ownership_changed(door: Chapter4Door, occupied: bool) -> void:
	if completed:
		return
	_refresh_capture_requirements()
	if not occupied:
		door.pending_units.clear()
		for index: int in range(_planned.size() - 1, -1, -1):
			if _planned[index]["gate_id"] == door.gate_id:
				_planned.remove_at(index)
	else:
		occupation_events += 1
		var tier: String = "last" if active_blue_doors().size() == 1 else str(mini(captured_count(), 3))
		if not _response_tiers.has(tier) and captured_count() < blue_count():
			_response_tiers[tier] = true
			for batch: Array in rules.response_batches(tier):
				if counterattacks.size() < boss_rules.max_extra_pending:
					counterattacks.append({"templates":batch.duplicate(), "target_gate":door.gate_id, "seed":_rng.randi()})
	objective_changed.emit()

## 中央编队守广场，小队优先自己的巷区；反扑仍先清失守门。
func _goal_for(unit: Chapter4Unit) -> Vector2:
	var escort: Node2D = unit.escort_boss()
	if escort != null:
		unit.tactical_mode = "boss_escort"
		unit.objective_position = escort.global_position
		unit.priority_target = null
		return escort.global_position
	if unit.escort_owner != null:
		unit.release_boss_escort()
	if unit.team == "enemy" and unit.category.ends_with("squad") and unit.response_gate_id.is_empty():
		var alley_doors: Array[Chapter4Door] = []
		for gate: Chapter4Door in doors:
			if gate.initial_blue and gate.gate_id != boss_rules.central_gate_id:
				alley_doors.append(gate)
		if Chapter4Tactics.nearest_door(unit.center(), alley_doors, true) != null:
			unit.checkpoint_index = unit.checkpoint_route.size()
	if unit.team != "enemy" or not unit.response_gate_id.is_empty() or unit.checkpoints_pending():
		return super._goal_for(unit)
	var center: Vector2 = Vector2(576, 400)
	var central: bool = not unit.category.ends_with("squad")
	var friends: Array[Node2D] = []
	for actor: Node in get_tree().get_nodes_in_group(&"player") + get_tree().get_nodes_in_group(&"chapter4_support"):
		if actor is Node2D:
			friends.append(actor as Node2D)
	var regional_doors: Array[Chapter4Door] = []
	for door: Chapter4Door in doors:
		if door.initial_blue and (door.gate_id == boss_rules.central_gate_id) == central:
			regional_doors.append(door)
	var lost: Chapter4Door = Chapter4Tactics.nearest_door(unit.center(), regional_doors, true)
	if lost != null and not central:
		return Chapter4Tactics.lost_gate_goal(unit, lost, Chapter4Tactics.nearest_friendly(lost.global_position, friends, 112.0))
	var target: Node2D = Chapter4Tactics.nearest_friendly(center, friends, 176.0 if central else 160.0)
	unit.tactical_mode = "central_control" if central else "central_support"
	unit.objective_position = center
	unit.priority_target = weakref(target) if target != null else null
	return target.global_position if target != null else center

## 登记巷战归属，不改地图或既有普通房路线。
func _spawn_unit(template: String, team_name: String, point: Vector2, source_gate: String = "", response_gate: String = "", roster: Array = [], seed_value: int = -1) -> Chapter4Unit:
	var unit: Chapter4Unit = super._spawn_unit(template, team_name, point, source_gate, response_gate, roster, seed_value)
	var keys: Dictionary = {"Blue0":"warehouse_lane", "Blue1":"staggered_lane", "Blue2":"courtyard", "Blue3":"south_service_lane", "Blue4":"staggered_lane"}
	unit.set_meta(&"boss_alley", keys.get(source_gate, "warehouse_lane"))
	if team_name == "enemy" and unit.category.ends_with("squad") and response_gate.is_empty():
		var points: PackedVector2Array = PackedVector2Array()
		for key: String in boss_rules.squad_checkpoint_routes.get(source_gate, []):
			var marker: Array = _tactics_plan["checkpoints"].get(key, [])
			if marker.size() == 2:
				points.append(Vector2(float(marker[0]), float(marker[1])))
		unit.set_tactical_route(points, "hold_key")
	for member: Enemy in unit.members:
		member.set_meta(&"chapter4_boss_controller", weakref(self))
	return unit

## 陈光环只加给其他敌人，来源本人不重复加算。
func boss_damage_bonus(source: Node) -> float:
	if not _role_alive("chen") or (is_instance_valid(source) and source.get("boss_role") == "chen"):
		return 0.0
	return 0.5

## 星熊光环同样排除来源本人。
func boss_defense_bonus(target: Node) -> float:
	if not _role_alive("hoshiguma") or (is_instance_valid(target) and target.get("boss_role") == "hoshiguma"):
		return 0.0
	return 1.0

## 各Boss已按自己的抗性减伤，此处只扣一次共享池。
func damage_shared_pool(amount: float, _source: Node) -> void:
	if not shared_active or final_defeated or completed:
		return
	shared_hp = maxf(0.0, shared_hp - maxf(0.0, amount))
	for boss: Node in bosses:
		if _boss_alive(boss) and bool(boss.get("shared_pool")):
			boss.set("current_hp", shared_hp)
	if shared_hp <= 0.0:
		final_defeated = true
		_settle_boss_drop()
		for boss: Node in bosses.duplicate():
			if is_instance_valid(boss) and bool(boss.get("shared_pool")):
				boss.call("die_from_shared_pool")
	_update_boss_hud()

## 共享池归零、两人倒下前，以整场用时分别判定两件专属藏品。
func _settle_boss_drop() -> void:
	for boss: Node in bosses:
		if is_instance_valid(boss) and bool(boss.get("shared_pool")) and boss.get("is_dead") != true:
			boss.set_meta(BOSS_DROPS.STARTED, true)
			boss.set_meta(BOSS_DROPS.ELAPSED, fight_seconds)
			BOSS_DROPS.settle(boss, "chen_hoshiguma")
			if BOSS_DROPS.has_loot_page(boss):
				BOSS_DROPS.settle(boss, "hoshiguma", null, "chen_hoshiguma")
			return

## 优先选被占领门，延迟施法保留可见倒计时并可随来源死亡取消。
func boss_restore_gate(source: Node, delay: float, reinforce: bool, lock_duration: float) -> bool:
	var choices: Array[Chapter4Door] = []
	for gate: Chapter4Door in doors:
		if gate.initial_blue and gate.captured:
			choices.append(gate)
	if choices.is_empty() and lock_duration > 0.0:
		choices = active_blue_doors()
	if choices.is_empty() or not _boss_alive(source):
		return false
	var gate: Chapter4Door = choices[_rng.randi_range(0, choices.size()-1)]
	var cast: Dictionary = {"source":weakref(source), "gate":weakref(gate), "left":delay, "reinforce":reinforce, "lock":lock_duration}
	if delay <= 0.0:
		_resolve_cast(cast)
	else:
		_casts.append(cast)
		gate.set_boss_warning(source, delay)
	return true

## 第一阶段即时援军选择敌方拥有的门，来源死亡能撤销未发队列。
func boss_reinforce_gate(source: Node) -> bool:
	var choices: Array[Chapter4Door] = active_blue_doors()
	if choices.is_empty() or not _boss_alive(source):
		return false
	return _queue_lowest(source, choices[_rng.randi_range(0, choices.size()-1)])

## 锁门可以选择任何蓝门；重叠只延长，士兵照常离场。
func boss_lock_gate(source: Node, duration: float) -> bool:
	if not _boss_alive(source):
		return false
	var choices: Array[Chapter4Door] = []
	for gate: Chapter4Door in doors:
		if gate.initial_blue and not gate.captured:
			choices.append(gate)
	if choices.is_empty():
		return false
	choices[_rng.randi_range(0, choices.size()-1)].lock_capture(source, duration)
	return true

## 只斩杀一支附近临时支援编队；三个可玩角色从不进入候选。
func boss_execute_support(source: Node, radius: float) -> bool:
	var selected: Chapter4Unit = null
	var best: float = radius * radius
	for unit: Chapter4Unit in units:
		if not is_instance_valid(unit) or unit.team != "support" or unit.alive_members().is_empty():
			continue
		var distance: float = (source as Node2D).global_position.distance_squared_to(unit.center())
		if distance <= best:
			best = distance
			selected = unit
	if selected == null:
		return false
	var hit_positions: Array[Vector2] = []
	var hit_facings: Array[Vector2] = []
	for member: Enemy in selected.alive_members():
		hit_positions.append(member.global_position)
		hit_facings.append(member.velocity.normalized() if member.velocity.length_squared() > 1.0 else Vector2.RIGHT if member.animated_sprite.flip_h else Vector2.LEFT)
	preload("res://scene/chapter4/chapter4_skill_flash.gd").spawn(source as Node2D, &"execution", hit_positions, hit_facings)
	for member: Enemy in selected.alive_members():
		member._take_damage(member.current_hp + 100.0, null, &"spell", true)
	return true

## 查询尚未结束的来源技能，避免旋盾与荆棘重叠或重复召唤。
func boss_effect_active(source: Node, kind: String) -> bool:
	for effect: Node in get_tree().get_nodes_in_group(&"chapter4_boss_effect"):
		if not effect.is_queued_for_deletion() and effect.get("active") == true and effect.get("kind") == kind and effect.call("belongs_to", source):
			return true
	return false

## 特效与来源绑定，由特效自身进行碰撞、弱点和伤害节流。
func boss_spawn_effect(source: Node, kind: String) -> Node2D:
	if not _boss_alive(source) or kind not in ["dragon", "shield"] or boss_effect_active(source, kind):
		return null
	if kind == "shield" and float(source.get("thorns_left")) > 0.0:
		return null
	var effect: Node2D = preload("res://scene/chapter4/chapter4_boss_effect.gd").new()
	_room.add_child(effect)
	effect.set("lifetime", boss_rules.shield_seconds if kind == "shield" else boss_rules.effect_seconds)
	if kind == "shield":
		if RunMode.is_battle():
			effect.set("lifetime", 6.0)
		effect.set("hit_damage", boss_rules.shield_damage)
	effect.set("hit_cooldown", boss_rules.hit_repeat_seconds)
	effect.call("setup", self, source, kind)
	return effect

## 死亡/阶段转换取消来源技能、门锁和未发援军，不影响其他来源。
func boss_cancel_skills(source: Node) -> void:
	for index: int in range(_casts.size() - 1, -1, -1):
		if (_casts[index]["source"] as WeakRef).get_ref() == source:
			_casts.remove_at(index)
	for gate: Chapter4Door in doors:
		if is_instance_valid(gate):
			gate.cancel_boss_effects(source)
	for index: int in range(counterattacks.size() - 1, -1, -1):
		var owner: WeakRef = counterattacks[index].get("source") as WeakRef
		if owner != null and owner.get_ref() == source:
			counterattacks.remove_at(index)
	if not is_inside_tree():
		return
	for effect: Node in get_tree().get_nodes_in_group(&"chapter4_boss_effect") + get_tree().get_nodes_in_group(&"chapter4_boss_skill_fx"):
		if bool(effect.call("belongs_to", source)):
			effect.queue_free()

## 延迟技能只由本房时钟推进，暂停和重试没有残留协程。
func _tick_casts(delta: float) -> void:
	for index: int in range(_casts.size() - 1, -1, -1):
		var cast: Dictionary = _casts[index]
		var source: Node = (cast["source"] as WeakRef).get_ref() as Node
		if not _boss_alive(source):
			_casts.remove_at(index)
			continue
		cast["left"] = float(cast["left"]) - delta
		if float(cast["left"]) <= 0.0:
			_casts.remove_at(index)
			_resolve_cast(cast)

## 夺门与后续增援原子结算；不会恢复本波被压制的预定编队。
func _resolve_cast(cast: Dictionary) -> void:
	var source: Node = (cast["source"] as WeakRef).get_ref() as Node
	var gate: Chapter4Door = (cast["gate"] as WeakRef).get_ref() as Chapter4Door
	if not _boss_alive(source) or gate == null:
		return
	gate.cancel_boss_warning(source)
	gate.restore_enemy_control()
	if float(cast["lock"]) > 0.0:
		gate.lock_capture(source, float(cast["lock"]))
	if bool(cast["reinforce"]):
		_queue_lowest(source, gate)

## 最低档根据门类型出兵，队列与现存人数均有上限。
func _queue_lowest(source: Node, gate: Chapter4Door) -> bool:
	var template: String = "weak_phalanx_melee6" if gate.gate_id == boss_rules.central_gate_id else "weak_squad_police4"
	var seed_value: int = _rng.randi()
	var roster: Array = Chapter4UnitCatalog.roster(template, seed_value)
	if not gate.captured and live_hostile_count() + roster.size() <= population_limit():
		_spawn_unit(template, "enemy", gate.global_position + gate.spawn_offset, gate.gate_id, "", roster, seed_value)
		_spawn_left = boss_rules.final_unit_spacing_seconds if _current_wave_index == 6 else boss_rules.unit_spacing_seconds
	else:
		if counterattacks.size() >= boss_rules.max_extra_pending:
			return false
		counterattacks.append({"templates":[template], "gate_id":gate.gate_id, "target_gate":"", "source":weakref(source), "seed":seed_value})
	return true

## 精确门ID查询，中央八叶仍是一组。
func _door(id: String) -> Chapter4Door:
	for gate: Chapter4Door in doors:
		if gate.gate_id == id:
			return gate
	return null

## 拒绝已释放、死亡或尚未配置的Boss引用。
func _boss_alive(boss: Variant) -> bool:
	return is_instance_valid(boss) and not boss.is_queued_for_deletion() and boss.get("is_dead") != true

## 身份光环只在该Boss存活时有效。
func _role_alive(role: String) -> bool:
	for boss: Node in bosses:
		if _boss_alive(boss) and boss.get("boss_role") == role:
			return true
	return false

## 清场仍由波次时钟判定，不因一个Boss死亡提前开门。
func _on_boss_defeated(boss: Node) -> void:
	boss_cancel_skills(boss)
	bosses.erase(boss)
	_update_boss_hud()

## 直接建立共用BossHud，单人及共享池由房间写入同一根血条。
func _build_boss_hud() -> void:
	var ui: CanvasLayer = _room.get_node("UI") as CanvasLayer
	_boss_hud = BossHud.new()
	ui.add_child(_boss_hud)
	_boss_hud.setup(null, "Chapter4BossHUD")
	_boss_label = _boss_hud.get("_title") as Label
	_boss_bar = _boss_hud.get("_bar") as ProgressBar
	_boss_bar.get_parent().hide()

## 最终双Boss始终只有一根血条，阶段转换不补生命。
func _update_boss_hud() -> void:
	if _boss_bar == null:
		return
	var live_boss: Node = null
	for boss: Node in bosses:
		if _boss_alive(boss):
			live_boss = boss
			break
	_boss_bar.get_parent().visible = live_boss != null and not completed
	if live_boss == null:
		return
	var maximum: float = shared_max_hp() if shared_active else float(live_boss.get("max_hp"))
	var current: float = shared_hp if shared_active else float(live_boss.get("current_hp"))
	var title: String = "陈 & 星熊" if shared_active else "陈" if live_boss.get("boss_role") == "chen" else "星熊"
	_boss_hud.show_health(title, current, maximum)
	_update_ultimate_meters()

## 共血阶段分别显示陈与星熊的主技能时钟，第一阶段没有这两个技能。
func _update_ultimate_meters() -> void:
	var index: int = 0
	for boss: Node in bosses:
		if not _boss_alive(boss):
			continue
		var meter: Vector2 = boss.call("ultimate_meter") as Vector2
		var role: StringName = StringName(boss.get("boss_role")) if shared_active else &""
		_boss_hud.set_ultimate_meter(index, meter, role)
		index += 1
	for hidden_index: int in range(index, 2):
		_boss_hud.set_ultimate_meter(hidden_index, Vector2(-1.0, 0.0))

## Skip one wave while retaining its resident Boss until the authored phase boundary.
func force_complete_current_wave() -> void:
	if completed:
		return
	if _current_wave_index < 0:
		_start_next_wave()
	_debug_clear_current_hostiles()
	_planned.clear()
	for boss: Node in bosses.duplicate():
		if not is_instance_valid(boss):
			continue
		boss_cancel_skills(boss)
		if _current_wave_index in [2, 5, 6]:
			bosses.erase(boss)
			boss.queue_free()
	_casts.clear()
	if _current_wave_index == 6:
		shared_hp = 0.0
		final_defeated = true
		_current_wave_index += 1
		_update_boss_hud()
		finish("debug")
		return
	_current_wave_index += 1
	_load_wave()
	objective_changed.emit()

## 一阶段护卫少于两人时，仅补一批四人；无敌方蓝门时等待夺回。
func _tick_escorts() -> void:
	for boss: Node in bosses:
		if not _boss_alive(boss) or int(boss.get("phase")) != 1:
			continue
		if _escort_count(boss) >= boss_rules.escort_refill_threshold:
			continue
		var source: Chapter4Door = null
		var distance: float = INF
		for gate: Chapter4Door in active_blue_doors():
			var candidate: float = gate.global_position.distance_squared_to((boss as Node2D).global_position)
			if candidate < distance:
				distance = candidate
				source = gate
		if source != null:
			_spawn_escort(boss as Node2D, boss_rules.escort_refill_count, source.global_position + source.spawn_offset, source.gate_id)

## 只统计属于该首领的活护卫，死亡姿态及其他军警不凑人数。
func _escort_count(boss: Node) -> int:
	var count: int = 0
	for unit: Chapter4Unit in units:
		if is_instance_valid(unit) and unit.escort_boss() == boss:
			count += unit.alive_members().size()
	return count

## 初始三盾两弩，补员两盾两弩；幸存护卫的槽位保持稳定。
func _spawn_escort(boss: Node2D, requested: int, point: Vector2, gate_id: String = "") -> void:
	var occupied: Array[Vector2] = []
	for existing: Chapter4Unit in units:
		if is_instance_valid(existing) and existing.escort_boss() == boss:
			for member: Enemy in existing.alive_members():
				occupied.append(member.get("formation_offset"))
	var slots: Array[Vector2] = []
	for slot: Vector2 in ESCORT_SLOTS:
		if not occupied.has(slot) and slots.size() < requested:
			slots.append(slot)
	if slots.is_empty():
		return
	var roster: Array[String] = []
	for index: int in range(slots.size()):
		roster.append("police_melee" if index % 2 == 0 else "police_ranged")
	var unit: Chapter4Unit = _spawn_unit("weak_squad_police4", "enemy", point, gate_id, "", roster)
	unit.set_meta(&"escort_source_gate", gate_id)
	unit.bind_boss_escort(boss, slots)

## 共血跨越多档也只起手一次，已有大招结束后补放。
func _tick_pair(delta: float) -> void:
	_pair_delay = maxf(0.0, _pair_delay - delta)
	if _pair_count >= 2 or _pair_delay > 0.0 or shared_hp > shared_max_hp() * (0.7 if _pair_count == 0 else 0.3):
		return
	var chen: Node = null
	var hoshi: Node = null
	for actor: Node in bosses:
		if _boss_alive(actor) and actor.get("shared_pool") == true:
			if actor.get("boss_role") == "chen":
				chen = actor
			else:
				hoshi = actor
	if chen != null and hoshi != null and chen.call("try_pair_strike", hoshi):
		_pair_count += 1
		_pair_delay = 20.0
