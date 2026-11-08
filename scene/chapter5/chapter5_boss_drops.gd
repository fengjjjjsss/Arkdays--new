## ===== 第五层干员Boss空降：难图／高难的Boss集团不随波次走蓝门，按触发条件从天而降 =====
## 开战时从本房波次登记全部干员Boss集团（按原波序），出波时由战场跳过这些槽；资源与 room_waves 保持原样。
## 触发（先到先降，第二次不早于第一次落地）：
##   - 第1次：第3波开始，或累计第2扇蓝门失守；
##   - 第2次（高难）：第5波开始，或累计第4扇蓝门失守。
## 落点：门失守触发落在最近仍被我方占着的失守门附近并去夺回；波次触发落在我方干员附近；
##   都找不到合法落点时退回原出兵蓝门与其余敌方蓝门附近。校验沿用博士空降（红门保护区、狭道、净空、可达）。
## 表现：半透明全队虚影从落点正上方降下，到点后完整编队半透明落地渐显；落点被占则悬停等待，超时换点重试。
## 落地集团计入敌方双预算与最终清敌，不加入活动批次、不锁固定波；全占门期间暂停，在途虚影撤回待降。
extends RefCounted
class_name Chapter5BossDrops

## ===== 常量 =====

const WAVE_TRIGGERS: Array[int] = [2, 4] ## 第n次空降的波次触发（0基波序：第3、第5波开始）。
const GATE_TRIGGERS: Array[int] = [2, 4] ## 第n次空降的累计失守蓝门数触发。
const WARN_SECONDS: float = 2.4 ## 虚影从天而降的时长，与博士部署一致。
const DROP_SECONDS: float = 0.2 ## 实体从悬停高度落地的时长。
const LANDING_GRACE: float = 0.15 ## 落地后额外的不攻击时间。
const COMMIT_TIMEOUT: float = 6.0 ## 落点被占的最长等待；超时撤回并重新选点。
const RETRY_SECONDS: float = 0.5 ## 找不到落点时的重试间隔。
const SKY_HEIGHT: float = 220.0 ## 虚影起点在落点正上方的高度。
const GATE_BAND: Vector2 = Vector2(48.0, 150.0) ## 门失守触发：离失守门的落点距离带。
const SQUAD_BAND: Vector2 = Vector2(140.0, 240.0) ## 波次触发：离我方干员的落点距离带。
const FALLBACK_BAND: Vector2 = Vector2(0.0, 160.0) ## 退回蓝门附近时的落点距离带。
const RED_PROTECT_SMALL: float = 112.0 ## 小红门部署保护区半径（同博士空降）。
const RED_PROTECT_WIDE: float = 176.0 ## 中央红门部署保护区半径（同博士空降）。
const EVENT_ACTIONS: Dictionary = {"descending": "queued", "landed": "dispatched", "aborted": "cancelled", "no_landing": "blocked"} ## 空降流水 -> 战场敌援事件动作。

## ===== 状态 =====

var plan: Array[Dictionary] = [] ## 待降集团：{template, roster, seed, gate, wave}，按原波序与门名稳定排序。
var landed: int = 0 ## 已落地次数，也是下一次空降在 plan 中的序号。
var lost_gates: Array[String] = [] ## 首次失守的蓝门，按失守顺序（夺回再失守不重复计）。
var job: Dictionary = {} ## 在途空降：{entry, point, gate, left, waited, marker}；空表示没有。
var drop_log: Array[Dictionary] = [] ## 空降流水（测试与审计）：{time, event, template, reason}。
var placement: DoctorPlacement = null ## 落点缓存与校验，首次触发时建立。
var _battle: Node = null ## 所属第五层战场。
var _retry_left: float = 0.0 ## 找点失败后的等待。
var _portraits: Dictionary = {} ## 演员ID -> 虚影素材首帧（裁去透明边）。

## ===== 登记 =====

## 绑定战场并从本房波次登记全部干员Boss集团；没有Boss集团的房间 plan 为空，整套逻辑不生效。
func setup(battle: Node, waves: Array) -> void:
	_battle = battle
	plan.clear()
	landed = 0
	lost_gates.clear()
	job = {}
	for wave_index: int in range(waves.size()):
		var wave: Dictionary = waves[wave_index] as Dictionary
		var gates: Dictionary = wave.get("gates", {}) as Dictionary
		var gate_ids: Array = gates.keys()
		gate_ids.sort()
		for gate_id: Variant in gate_ids:
			var templates: Array = gates[gate_id] as Array
			var rosters: Array = (wave.get("rosters", {}) as Dictionary).get(gate_id, []) as Array
			var seeds: Array = (wave.get("seeds", {}) as Dictionary).get(gate_id, []) as Array
			for slot: int in range(templates.size()):
				var template_id: String = str(templates[slot])
				if not Chapter5BossCatalog.has_template(template_id):
					continue
				var roster: Array = (rosters[slot] as Array).duplicate() if slot < rosters.size() else Array(Chapter5BossCatalog.roster(template_id))
				var seed_value: int = int(seeds[slot]) if slot < seeds.size() else (template_id + str(gate_id) + str(wave_index)).hash()
				plan.append({"template": template_id, "roster": roster, "seed": seed_value, "gate": str(gate_id), "wave": wave_index})

## 波次出兵是否跳过该模板（已登记为空降的Boss集团）。
func owns(template_id: String) -> bool:
	if not Chapter5BossCatalog.has_template(template_id):
		return false
	for entry: Dictionary in plan:
		if str(entry["template"]) == template_id:
			return true
	return false

## 还有未落地的空降（清敌胜利须等它们落地并被消灭）。
func pending() -> bool:
	return landed < plan.size()

## 我方首次攻陷一扇初始蓝门：计入累计失守数。
func note_gate_lost(gate_id: String) -> void:
	if not lost_gates.has(gate_id):
		lost_gates.append(gate_id)

## ===== 推进 =====

## 每战斗帧：全占门暂停并撤回在途虚影；在途则推进降落与提交；否则检查下一次触发并选点。
func step(delta: float) -> void:
	if _battle == null or not pending() or bool(_battle.get("completed")):
		return
	if bool(_battle.get("full_capture_hold")):
		if not job.is_empty():
			_abort_job("full_capture")
		return
	if not job.is_empty():
		_advance_job(delta)
		return
	var reason: String = trigger_reason(landed)
	if reason.is_empty():
		return
	_retry_left -= delta
	if _retry_left > 0.0:
		return
	if not _start_job(reason):
		_retry_left = RETRY_SECONDS

## 第 index 次空降的触发原因："gate"（失守门数达标，优先）、"wave"（波次达标）或空串（未触发）。
func trigger_reason(index: int) -> String:
	var trigger: int = mini(index, WAVE_TRIGGERS.size() - 1)
	if lost_gates.size() >= GATE_TRIGGERS[trigger]:
		return "gate"
	if int(_battle.get("_current_wave_index")) >= WAVE_TRIGGERS[trigger]:
		return "wave"
	return ""

## 选落点并放出虚影；返回是否成功开始。
func _start_job(reason: String) -> bool:
	var entry: Dictionary = plan[landed]
	var members: int = (entry["roster"] as Array).size()
	if not bool(_battle.call("_hostile_budget_fits", 1, members)):
		return false
	if placement == null:
		placement = DoctorPlacement.new()
		placement.setup(_battle.get("_room") as Node2D, _battle.get("doors") as Array, RED_PROTECT_SMALL, RED_PROTECT_WIDE)
	var gate: String = _target_gate() if reason == "gate" else ""
	var point: Vector2 = Vector2(INF, INF)
	if not gate.is_empty():
		point = _landing(_door_point(gate, true), GATE_BAND, members)
	if not point.is_finite() and reason == "wave":
		var squad: Vector2 = _squad_center()
		if squad.is_finite():
			point = _landing(squad, SQUAD_BAND, members)
	if not point.is_finite():
		point = _fallback_landing(str(entry["gate"]), members)
	if not point.is_finite():
		_note("no_landing", entry, reason)
		return false
	var room: Node2D = _battle.get("_room") as Node2D
	var marker: DoctorController.DeployGhost = DoctorController.DeployGhost.new()
	marker.name = "BossDrop_%d" % landed
	var sky: Vector2 = point + Vector2(0.0, -SKY_HEIGHT)
	marker.setup(_ghost_figures(entry), point, WARN_SECONDS, func() -> Vector2: return sky)
	room.add_child(marker)
	job = {"entry": entry, "point": point, "gate": gate, "left": WARN_SECONDS, "waited": 0.0, "marker": weakref(marker), "reason": reason}
	_note("descending", entry, reason)
	return true

## 虚影降落到点后再校验落点与预算并整队落地；被占悬停等待，超时撤回重新选点。
func _advance_job(delta: float) -> void:
	var marker: DoctorController.DeployGhost = (job["marker"] as WeakRef).get_ref() as DoctorController.DeployGhost
	if float(job["left"]) > 0.0:
		job["left"] = float(job["left"]) - delta
		if marker != null:
			marker.left = maxf(0.0, float(job["left"]))
		if float(job["left"]) > 0.0:
			return
	job["waited"] = float(job["waited"]) + delta
	var entry: Dictionary = job["entry"] as Dictionary
	var members: int = (entry["roster"] as Array).size()
	var point: Vector2 = job["point"] as Vector2
	var block: String = placement.final_check(point, members, false, true)
	if block.is_empty() and not bool(_battle.call("_hostile_budget_fits", 1, members)):
		block = "budget"
	if block.is_empty() and _land(entry, point, str(job["gate"])):
		if marker != null:
			marker.queue_free()
		job = {}
		landed += 1
		return
	if marker != null:
		marker.blocked = true
	if float(job["waited"]) >= COMMIT_TIMEOUT:
		_abort_job(block if not block.is_empty() else "spawn_failed")

## 完整编队落地；成员被挤进红门保护区／墙内／界外时整队撤回，下次重新选点。
func _land(entry: Dictionary, point: Vector2, gate: String) -> bool:
	var unit: Chapter4Unit = _battle.call("_spawn_unit", str(entry["template"]), "enemy", point, "", gate, entry["roster"] as Array, int(entry["seed"])) as Chapter4Unit
	if unit == null:
		return false
	var member_block: String = placement.members_check(unit.members)
	if not member_block.is_empty():
		_discard(unit)
		_note("member_rejected", entry, member_block)
		return false
	_battle.call("_tag", unit, "boss_drop")
	unit.set_meta(&"chapter5_boss_drop", landed)
	_drop_in(unit)
	_note("landed", entry, str(job.get("reason", "")))
	return true

## 撤回在途虚影，下一帧起按当前局面重新选点（不消耗本次空降）。
func _abort_job(reason: String) -> void:
	var marker: DoctorController.DeployGhost = (job["marker"] as WeakRef).get_ref() as DoctorController.DeployGhost
	if marker != null:
		marker.queue_free()
	_note("aborted", job["entry"] as Dictionary, reason)
	job = {}
	_retry_left = RETRY_SECONDS

## 终局或清房：撤去在途虚影，不再空降。
func stop() -> void:
	if not job.is_empty():
		var marker: DoctorController.DeployGhost = (job["marker"] as WeakRef).get_ref() as DoctorController.DeployGhost
		if marker != null:
			marker.queue_free()
	job = {}

## ===== 落点 =====

## 门失守触发的目标门：最近失守且仍被我方占着的门；都已被夺回时取最近失守的门。
func _target_gate() -> String:
	for index: int in range(lost_gates.size() - 1, -1, -1):
		for door: Chapter4Door in _battle.get("doors") as Array:
			if door.gate_id == lost_gates[index] and door.captured:
				return door.gate_id
	return str(lost_gates.back()) if not lost_gates.is_empty() else ""

## 门的位置；spawn 为真时取接兵点。
func _door_point(gate_id: String, spawn: bool) -> Vector2:
	for door: Chapter4Door in _battle.get("doors") as Array:
		if door.gate_id == gate_id:
			return door.global_position + door.spawn_offset if spawn else door.global_position
	return Vector2(INF, INF)

## 站立的我方干员中心；全员倒地时返回无效点。
func _squad_center() -> Vector2:
	var total: Vector2 = Vector2.ZERO
	var count: int = 0
	for node: Node in _battle.get_tree().get_nodes_in_group(&"player"):
		if node is Node2D and node.get("is_dead") != true and node.get("is_downed") != true:
			total += (node as Node2D).global_position
			count += 1
	return total / float(count) if count > 0 else Vector2(INF, INF)

## 目标距离带内（不足时放宽到1.6倍外沿）第一个通过最终校验、且能走到目标的落点。
func _landing(target: Vector2, band: Vector2, members: int) -> Vector2:
	if not target.is_finite():
		return Vector2(INF, INF)
	var options: Array[Vector2] = placement.near(target, band.x, band.y, 10)
	options.append_array(placement.near(target, band.y, band.y * 1.6, 6))
	for point: Vector2 in options:
		if placement.final_check(point, members, false, true, target).is_empty():
			return point
	return Vector2(INF, INF)

## 退回原出兵蓝门、再到其余仍属敌方的蓝门附近找落点。
func _fallback_landing(origin_gate: String, members: int) -> Vector2:
	var targets: Array[Vector2] = [_door_point(origin_gate, true)]
	for door: Chapter4Door in _battle.call("active_blue_doors") as Array:
		targets.append(door.global_position + door.spawn_offset)
	for target: Vector2 in targets:
		var point: Vector2 = _landing(target, FALLBACK_BAND, members)
		if point.is_finite():
			return point
	return Vector2(INF, INF)

## ===== 表现 =====

## 虚影全队站位：用与落地相同的模板、名册与种子建一个不入树的临时编队算偏移，每名成员配素材首帧。
func _ghost_figures(entry: Dictionary) -> Array[Dictionary]:
	var members: Array = entry["roster"] as Array
	var probe: Chapter4Unit = _battle.call("_create_unit", str(entry["template"])) as Chapter4Unit
	probe.setup(str(entry["template"]), "enemy", int(entry["seed"]))
	probe.set_authored_roster(members)
	var offsets: Array[Vector2] = probe.formation_offsets()
	probe.free()
	var figures: Array[Dictionary] = []
	for index: int in range(members.size()):
		var actor_id: String = str(members[index])
		var offset: Vector2 = offsets[index] if index < offsets.size() else Vector2.ZERO
		figures.append({"face": _actor_texture(actor_id), "offset": offset, "height": 34.0 if Chapter5BossCatalog.is_boss_actor(actor_id) else 24.0})
	return figures

## 演员移动动画首帧，裁去透明边；取不到时返回空（虚影画简易剪影）。
func _actor_texture(actor_id: String) -> Texture2D:
	if _portraits.has(actor_id):
		return _portraits[actor_id] as Texture2D
	var frames: SpriteFrames = null
	var animation: StringName = &"move"
	if Chapter5BossCatalog.is_boss_actor(actor_id):
		var config: EnemyConfig = Chapter5BossCatalog.boss_config(actor_id)
		if config != null:
			frames = config.enemy_frames
			animation = config.move_animation_name
	else:
		var actor: Chapter4ActorConfig = Chapter5UnitCatalog.actor_config(actor_id)
		if actor != null:
			frames = actor.enemy_frames
	var texture: Texture2D = null
	if frames != null:
		if not frames.has_animation(animation):
			var names: PackedStringArray = frames.get_animation_names()
			animation = StringName(names[0]) if not names.is_empty() else &""
		if animation != &"" and frames.get_frame_count(animation) > 0:
			texture = _trimmed(frames.get_frame_texture(animation, 0))
	_portraits[actor_id] = texture
	return texture

## 裁去帧四周透明边，使虚影身高按本体计算。
func _trimmed(source: Texture2D) -> Texture2D:
	if source == null:
		return null
	var image: Image = source.get_image()
	if image == null or image.is_empty():
		return source
	if image.is_compressed():
		image.decompress()
	var used: Rect2i = image.get_used_rect()
	if used.size.x <= 0 or used.size.y <= 0:
		return source
	return ImageTexture.create_from_image(image.get_region(used))

## 虚影变实体：成员从悬停高度半透明落地并渐显，落地前冻结物理与攻击（不对落点造成无预警伤害）。
func _drop_in(unit: Chapter4Unit) -> void:
	for member: Enemy in unit.members:
		member.set_physics_process(false)
		if member is Chapter4Actor:
			member.set("_attack_left", DROP_SECONDS + LANDING_GRACE)
		var sprite: AnimatedSprite2D = member.get("animated_sprite") as AnimatedSprite2D
		if sprite != null:
			var rest: Vector2 = sprite.position
			sprite.position = rest + Vector2(0, -DoctorController.DeployGhost.HOVER)
			sprite.modulate.a = DoctorController.DeployGhost.ALPHA
			var tween: Tween = member.create_tween()
			tween.tween_property(sprite, "position", rest, DROP_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tween.parallel().tween_property(sprite, "modulate:a", 1.0, DROP_SECONDS)
		var timer: SceneTreeTimer = _battle.get_tree().create_timer(DROP_SECONDS, false, true)
		timer.timeout.connect(_wake_member.bind(weakref(member)))

## 落地后恢复成员物理（实例已释放则跳过）。
static func _wake_member(ref: WeakRef) -> void:
	var member: Object = ref.get_ref()
	if is_instance_valid(member) and not (member as Node).is_queued_for_deletion():
		(member as Node).set_physics_process(true)

## 撤回未提交的编队：不结算击杀与掉落。
func _discard(unit: Chapter4Unit) -> void:
	(_battle.get("units") as Array).erase(unit)
	for member: Enemy in unit.members:
		if is_instance_valid(member):
			member.is_dead = true
			member.remove_from_group(&"enemy")
	unit.queue_free()

## 记一条空降流水，同时按敌援事件词汇写入战场流水（键 boss_drop:<模板>）。
func _note(event: String, entry: Dictionary, reason: String) -> void:
	drop_log.append({"time": float(_battle.get("battle_time")), "event": event, "template": str(entry.get("template", "")), "reason": reason})
	while drop_log.size() > 64:
		drop_log.remove_at(0)
	var action: String = str(EVENT_ACTIONS.get(event, ""))
	if not action.is_empty():
		_battle.call("_log", "boss_drop:" + str(entry.get("template", "")), action)
