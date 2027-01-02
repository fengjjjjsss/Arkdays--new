## ===== 卡普阿：战斗模式第一层平行Boss =====
extends Enemy

const BOSS_DROPS: Script = preload("res://scene/items/collectible_boss_drops.gd")
const BOSS_ID: String = "rabid_hound_promax"
const RUN: StringName = &"run"
const POUNCE: StringName = &"pounce"
const BITE: StringName = &"bite"
const BACKHOP: StringName = &"backhop"
const POUNCE_RANGE: float = 152.0
const POUNCE_MIN_TRAVEL: float = 56.0 ## 左向奔跑图集的可见身长约224纹素，按0.25换算。
const POUNCE_COOLDOWN: float = 4.5
const BITE_RANGE: float = 26.0
const POUNCE_SPEED: float = 460.0
const BACKHOP_SPEED: float = 145.0
const HIT_RADIUS: float = 13.0
const ATTACK_RECOVERY: float = 0.65

var _action: StringName = RUN
var _heading: Vector2 = Vector2.LEFT
var _recovery: float = 0.25 ## 出生后短暂缓冲，避免贴身刷出时立即起咬。
var _pounce_cooldown_left: float = 0.0 ## 从前扑起手计时，撕咬和后跳期间也递减。
var _hit_targets: Dictionary = {}
var _pounce_origin: Vector2 = Vector2.ZERO ## 计算实际前扑位移。
## 扑咬有效窗口跨多帧，每段动作只在首次挥出时播放一次。
var _released: bool = false
var _pounce_stopped: bool = false ## 碰墙或命中且达到最短距离后收势。
var _hud: BossHud

## 应用基类危机与图集倍率，建立血条并从出场开始计时。
func _ready() -> void:
	super._ready()
	animated_sprite.offset = Vector2(0.0, -48.0)
	_hud = BossHud.new()
	add_child(_hud)
	_hud.setup(self, "RabidHoundHUD")
	BOSS_DROPS.begin(self)

## 追击沿用格心寻路，攻击与后跳进入朝向锁定的动作。
func _physics_process(delta: float) -> void:
	if is_dead:
		return
	BOSS_DROPS.advance(self, delta)
	_recovery = maxf(0.0, _recovery - delta)
	_pounce_cooldown_left = maxf(0.0, _pounce_cooldown_left - delta)
	if _action != RUN:
		_advance_action(delta)
		return
	_advance_effect_status(delta)
	var target: Player = _find_player()
	if target != null and not _lure_active() and not is_attack_suppressed() and _recovery <= 0.0 and not _target_is_elevated(target):
		var distance: float = global_position.distance_to(target.global_position)
		var attack_range: float = POUNCE_RANGE if _pounce_cooldown_left <= 0.0 else BITE_RANGE
		if distance <= attack_range and _line_clear(global_position, target.global_position):
			var direction: Vector2 = global_position.direction_to(target.global_position)
			_start_action(BITE if distance <= BITE_RANGE else POUNCE, direction)
			return
	super._physics_process(delta)
	_face(velocity)
	if velocity.length_squared() > 1.0 and not status.is_stunned():
		animated_sprite.play(RUN)
	else:
		animated_sprite.pause()

## 动作开始时锁定方向并清空本次命中账本，动画帧决定移动与伤害窗口。
func _start_action(action: StringName, direction: Vector2) -> void:
	_action = action
	if action == POUNCE:
		_pounce_cooldown_left = POUNCE_COOLDOWN
		_pounce_origin = global_position
	_hit_targets.clear()
	_pounce_stopped = false
	_released = false
	velocity = Vector2.ZERO
	_face(direction)
	animated_sprite.play(action)
	animated_sprite.set_frame_and_progress(0, 0.0)

## 地面碰撞截停冲刺和后跳，停步后仍播完收势。
func _advance_action(delta: float) -> void:
	_advance_effect_status(delta)
	_update_targeting(delta)
	_update_external_slow(delta)
	_update_hit_blink(delta)
	if status.is_stunned():
		_return_to_run()
		return
	var frame: int = animated_sprite.frame
	var start: Vector2 = global_position
	if _action == POUNCE and not _pounce_stopped and frame >= 2 and frame <= 4:
		var collision: KinematicCollision2D = move_and_collide(_heading * POUNCE_SPEED * delta)
		_hit_sweep(start, global_position)
		var minimum_reached: bool = _pounce_origin.distance_squared_to(global_position) >= POUNCE_MIN_TRAVEL * POUNCE_MIN_TRAVEL
		_pounce_stopped = collision != null or (minimum_reached and not _hit_targets.is_empty())
	elif _action == BITE and frame >= 2 and frame <= 3:
		_hit_sweep(start, start)
	elif _action == BACKHOP and frame >= 1 and frame <= 4:
		move_and_collide(-_heading * BACKHOP_SPEED * delta)

## 扑食沿实际扫过的路段和前方牙口判定；每个动作对每名队员最多命中一次。
func _hit_sweep(start: Vector2, finish: Vector2) -> void:
	if is_attack_suppressed():
		return
	if not _released:
		_released = true
		_show_release(_heading, true, global_position, BITE_RANGE, COMBAT_FEEDBACK.Weapon.BITE)
	var reach: float = BITE_RANGE - HIT_RADIUS
	var near_muzzle: Vector2 = start + _heading * reach
	var far_muzzle: Vector2 = finish + _heading * reach
	for node: Node in get_tree().get_nodes_in_group(PLAYER_GROUP_NAME):
		var actor: Player = node as Player
		if actor == null or actor.current_hp <= 0.0 or _target_is_elevated(actor):
			continue
		if _hit_targets.has(actor.get_instance_id()):
			continue
		var point: Vector2 = actor.global_position
		var nearest: Vector2 = near_muzzle
		if not near_muzzle.is_equal_approx(far_muzzle):
			nearest = Geometry2D.get_closest_point_to_segment(point, near_muzzle, far_muzzle)
		if nearest.distance_squared_to(point) > HIT_RADIUS * HIT_RADIUS or not _line_clear(global_position, point):
			continue
		_hit_targets[actor.get_instance_id()] = true
		var amount: float = boss_aura_damage(resolve_outgoing_damage(config.touch_damage), &"melee")
		actor.receive_attack(amount, &"melee", self)

## 视线检查阻止穿墙和隔高台命中。
func _line_clear(from: Vector2, to: Vector2) -> bool:
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(from, to, 1 | 16, [get_rid()])
	return get_world_2d().direct_space_state.intersect_ray(query).is_empty()

## 源图朝左；沿攻击锁定方向或实际追击方向翻转。
func _face(direction: Vector2) -> void:
	if direction.length_squared() <= 0.0001:
		return
	_heading = direction.normalized()
	if absf(_heading.x) > 0.01:
		animated_sprite.flip_h = _heading.x > 0.0

## 撕咬后后跳脱离；扑食落地后贴近目标时再接一口。
func _on_animation_finished() -> void:
	if is_dead:
		super._on_animation_finished()
		return
	if _action == POUNCE:
		var target: Player = _find_player()
		if target != null and not _target_is_elevated(target) and not is_attack_suppressed() and not _lure_active() and global_position.distance_to(target.global_position) <= BITE_RANGE and _line_clear(global_position, target.global_position):
			_start_action(BITE, global_position.direction_to(target.global_position))
			return
	if _action == POUNCE or _action == BITE:
		_start_action(BACKHOP, _heading)
	elif _action == BACKHOP:
		_return_to_run()

## 清空突进前的导航缓存，下一段追击从新的位置重新寻路。
func _return_to_run() -> void:
	_action = RUN
	_recovery = ATTACK_RECOVERY
	_reset_navigation_route()
	animated_sprite.play(RUN)
	animated_sprite.pause()

## 身体重叠不另外扣血，只有主动扑咬结算。
func _on_touch_body_entered(_body: Node2D) -> void:
	pass

## 锁定动作期间保持既有目标，落地后可重新索敌。
func _target_action_locked() -> bool:
	return _action != RUN or super._target_action_locked()

## 实际受击后刷新共享血条。
func _apply_resolved_damage(amount: float, source: Player = null, kind: StringName = &"direct") -> void:
	super._apply_resolved_damage(amount, source, kind)
	if not is_dead:
		_hud.refresh()

## 只在致死时结算专属掉落，播放倒地动画并由基类释放波次占位。
func _die() -> void:
	if is_dead:
		return
	BOSS_DROPS.settle(self, BOSS_ID)
	_spawn_boss_pickups.call_deferred(global_position)
	_hud.stop_low_hp_tween()
	_hud.hide()
	super._die()
