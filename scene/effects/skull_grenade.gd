## ===== 友方碎骨榴弹：飞行或天降、一次爆炸、无友伤；防御按 defense_scale 结算 =====
extends Node2D

class_name SkullGrenade

const W_BOX_EFFECTS: Script = preload("res://scene/combat/w_box_effects.gd")

var source: Player = null ## 实际发射者，用于击杀和输出归因。
var damage: float = 3.0 ## 基础值由碎骨按 (7 + 加成) × 倍率 写入，不再自带倍率假设。
var damage_kind: StringName = &"explosion" ## 熔弹改为法术。
var repay_break_bonus: int = 0 ## 奉还II：发射时快照，仅这次主动技能额外破防。
var magic_ignore: float = 0.0 ## 熔弹II忽略固定法抗。
var defense_scale: float = 1.0 ## 只无视一部分防御：碎骨穿甲弹 = 0.5，其余 1.0（完全遵守防御）。
var homing: bool = false ## 可选弹体追踪；仅发射方显式启用，地面强化保持关闭。
var homing_radius: float = 120.0 ## 索敌半径（px）。
var homing_turn_rate: float = 300.0 ## 每秒最大转向（度），避免变成全图必中。
const DEFAULT_BLAST_RADIUS: float = 32.0 ## 圈与命中共用半径的基准值；实际半径由入树乘链给出。
var blast_radius: float = DEFAULT_BLAST_RADIUS ## 圈与命中共用半径。
var show_landing_marker: bool = true ## 强化五连天降只保留角色主准心。
var from_sky: bool = false ## E天降，其余为沿枪口方向飞行。
var direction: Vector2 = Vector2.RIGHT ## 飞行榴弹的方向。
var speed: float = 200.0 ## 飞行速度。
var delay: float = 0.6 ## 天降延迟。
var pierce_remaining: int = 0 ## 穿甲道具沿用穿透敌人数量。
var radius_scale: float = 1.0 ## 转进II：本枚主动E的范围倍率（在原半径链之后乘一次，落点圈/判定/特效共用）。
var refund_on_hit: bool = false ## 转进III：本枚首次对敌人产生合法受伤回执时向原发射者返还1格（只返一次）。
var is_crit: bool = false ## 瞬爆：生成时确定的暴击结果；伤害倍率与重炮半径已在入树前写入。
var _remaining: float = 0.0
var _detonated: bool = false
var _hit_ids: Array[int] = [] ## 穿透时同一敌人不重复触发接触。
var _bounces: int = 0 ## 抛物（碎骨）：已经弹开的次数。

const MAX_BOUNCES: int = 3 ## 抛物最多弹 3 次（防止在窄缝里无限弹）
const BOUNCE_MIN_FLIGHT: float = 0.4 ## 弹开后至少再飞这么久，避免贴墙立刻炸

## 注册为友方弹丸，远离敌方危险预测组。
func _ready() -> void:
	blast_radius *= CollectibleCatalog.explosion_radius_scale() * maxf(radius_scale, 0.01) ## C026 与转进II：命中、落点圈与爆炸帧共用
	add_to_group(&"skull_grenade")
	_remaining = delay if from_sky else 2.0
	z_index = 7
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

## 连续扫掠防高速穿敌；天降固定锁点不追踪准心。
func _physics_process(delta: float) -> void:
	if _detonated:
		return
	_remaining -= delta
	if homing and not from_sky:
		_steer_toward_target(delta)
	if not from_sky:
		var next: Vector2 = global_position + direction * speed * delta
		var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, next, 1 | 8)
		query.collide_with_areas = true
		var hit: Dictionary = get_world_2d().direct_space_state.intersect_ray(query)
		if not hit.is_empty():
			global_position = hit["position"]
			var target: Node = hit["collider"] as Node
			var enemy: Enemy = target as Enemy
			if enemy == null and target != null:
				enemy = target.get_parent() as Enemy
			if enemy == null and _bounce_enabled():
				_bounce(hit["normal"] as Vector2)
			elif enemy != null and pierce_remaining > 0:
				if not _hit_ids.has(enemy.get_instance_id()):
					_hit_ids.append(enemy.get_instance_id())
					pierce_remaining -= 1
					_apply_explosion()
				global_position = next
			else:
				_detonate()
				return
		else:
			global_position = next
	if _remaining <= 0.0:
		_detonate()
	queue_redraw()

## 显式启用追踪的榴弹限定索敌半径与每秒转向，命中后仍是一次普通爆炸。
func _steer_toward_target(delta: float) -> void:
	var nearest: Enemy = null
	var best: float = homing_radius
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy == null or enemy.is_dead:
			continue
		var gap: float = global_position.distance_to(enemy.global_position)
		if gap <= best:
			best = gap
			nearest = enemy
	if nearest == null:
		return
	var want: Vector2 = global_position.direction_to(nearest.global_position)
	if want.is_zero_approx():
		return
	var step: float = deg_to_rad(homing_turn_rate) * delta
	direction = direction.rotated(clampf(direction.angle_to(want), -step, step)).normalized()

## 抛物（碎骨）：撞到障碍物时沿表面法线弹开，而不是直接引爆；最多 MAX_BOUNCES 次。
func _bounce(normal: Vector2) -> void:
	if normal.is_zero_approx() or _bounces >= MAX_BOUNCES:
		_detonate()
		return
	_bounces += 1
	direction = direction.bounce(normal).normalized()
	global_position += normal * 2.0
	_remaining = maxf(_remaining, BOUNCE_MIN_FLIGHT)


## 抛物（碎骨，series `sk_ricochet`）：只对"瞄准障碍物发射的飞行榴弹"生效（天降榴弹没有飞行段）。
func _bounce_enabled() -> bool:
	if from_sky or _bounces >= MAX_BOUNCES:
		return false
	return _owner_stat("ricochet", "grenade_bounce") > 0.0


## 只遍历敌人，墙体不阻止爆炸范围内的伤害。
func _apply_explosion() -> void:
	var accepted: bool = false
	var kills: int = 0
	var owner: Player = source if is_instance_valid(source) else null
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy == null or enemy.is_dead or enemy.global_position.distance_to(global_position) > blast_radius:
			continue
		var was_broken: bool = enemy.has_method("has_defense_break") and bool(enemy.call("has_defense_break"))
		var receipt: int = enemy.damage_receipt_serial
		CollectibleCombat.on_grenade_hit(enemy, source, was_broken)
		if has_meta(&"w_basic_projectile"):
			W_BOX_EFFECTS.hit_basic(self, enemy, owner, damage, damage_kind, W_BOX_EFFECTS.blast_defense_scale(owner, enemy, defense_scale))
		elif damage_kind == &"spell":
			enemy.take_spell_damage(damage, source if is_instance_valid(source) else null, magic_ignore)
		else:
			enemy._take_damage(damage, source if is_instance_valid(source) else null, damage_kind, false, defense_scale)
		W_BOX_EFFECTS.soul_hit(enemy, owner)
		accepted = accepted or enemy.damage_receipt_serial != receipt
		if enemy.is_dead and owner != null and enemy.kill_credit() == owner:
			kills += 1
			if owner.has_method("record_field_repair_kill"):
				owner.call("record_field_repair_kill")
		if not enemy.is_dead:
			_apply_bone_slash_break(enemy, was_broken)
			if repay_break_bonus > 0 and enemy.damage_receipt_serial != receipt:
				enemy.add_defense_break(repay_break_bonus)
				if is_instance_valid(source) and source.has_method("_on_defense_break_applied"):
					source.call("_on_defense_break_applied")
	W_BOX_EFFECTS.reward_explosion(owner, kills)
	## 转进III：命中多人也只返1格；空炸/全部被无敌拒绝不返；发射者已释放则不补发。
	if refund_on_hit and accepted:
		refund_on_hit = false
		if is_instance_valid(source) and source.has_method("on_redeploy_grenade_hit"):
			source.call("on_redeploy_grenade_hit")
	_spawn_flash()


## 骨斩（碎骨）：榴弹伤害施加破防与减速；命中"已经破防"的敌人时——
## 有骨斩III 则破防等级 +1，没有 III 就按普通施加处理（等级取较大者，但会**刷新持续时间与减速**）。
func _apply_bone_slash_break(enemy: Enemy, was_broken: bool) -> void:
	var break_levels: int = int(round(_owner_stat("bone_slash", "break_levels")))
	if break_levels <= 0 or not enemy.has_method("apply_defense_break"):
		return
	var break_up: int = int(round(_owner_stat("bone_slash", "grenade_break_up")))
	if was_broken and break_up > 0:
		enemy.call("add_defense_break", break_up)
	else:
		enemy.call("apply_defense_break", break_levels)
	var seconds: float = _owner_stat("bone_slash", "break_slow_seconds")
	if seconds > 0.0 and enemy.has_method("apply_external_slow"):
		var multiplier: float = _owner_stat("bone_slash", "break_slow_multiplier")
		enemy.call("apply_external_slow", multiplier if multiplier > 0.0 else 0.6, seconds)
	## 通知发射者（机动伽马：施加破防即清上下平台冷却）
	if is_instance_valid(source) and source.has_method("_on_defense_break_applied"):
		source.call("_on_defense_break_applied")


## 读发射者（碎骨）某系列的数值项；没有发射者时为 0。
func _owner_stat(short_id: String, stat_key: String) -> float:
	if not is_instance_valid(source):
		return 0.0
	return GameState.get_role_series_stat(GameState.role_of(source), short_id, stat_key)

## 单颗最终爆炸仅结算一次，且不会因为发射者倒地取消已发榴弹。
func _detonate() -> void:
	if _detonated:
		return
	_detonated = true
	_apply_explosion()
	queue_free()

## 碎骨起爆用独立的贴地裂口，卷火和爆炸声沿用原版。妙妙枪的特殊弹体保留原动画。
func _spawn_flash() -> void:
	if has_meta(&"w_basic_projectile"):
		## 妙妙枪借用判定，保持原有专属画面和播放层级。
		var flash: AnimatedSprite2D = AnimatedSprite2D.new()
		flash.sprite_frames = PixelFx.BLAST_FRAMES
		flash.z_index = 8
		flash.scale = Vector2.ONE * blast_radius / 28.0
		get_parent().add_child(flash)
		flash.global_position = global_position
		flash.play(&"explode")
		flash.animation_finished.connect(flash.queue_free)
	else:
		PixelFx.blast_sprite(get_parent(), global_position, blast_radius / 28.0,
			preload("res://resources/animation/fx/skull_grenade_frames.tres"))
	var audio: Node = get_node_or_null("/root/AudioManager")
	if audio != null:
		audio.call("play_sfx", AudioManager.SFX_EXPLOSION, -12.0)

## 使用Boss榴弹配色，友方天降圈使用青色。
func _draw() -> void:
	var point: Vector2 = Vector2.ZERO
	if from_sky:
		var progress: float = clampf(1.0 - _remaining / delay, 0.0, 1.0)
		if show_landing_marker:
			draw_arc(Vector2.ZERO, blast_radius, 0, TAU, 32, Color(0.35, 0.95, 0.85, 0.8), 1)
		point.y = -96.0 * (1.0 - progress * progress)
	draw_rect(Rect2(point - Vector2(2, 3), Vector2(4, 6)), Color("17131c"))
	draw_rect(Rect2(point - Vector2(1, 2), Vector2(2, 3)), Color("9c694a"))
