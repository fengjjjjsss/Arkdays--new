## =============================================================================
## enemy_ranged.gd — 远程施法者敌人（map3 起出现）
## =============================================================================
## 继承 enemy.gd 的导航/巡逻/受击/死亡/掉落；额外行为：
##   - 保持距离感：追击时距玩家 < MIN_COMBAT_DIST 则停止接近
##     （覆写 _compute_move_direction）
##   - 射击：距玩家 < SHOOT_RANGE 时每 ATTACK_CD 秒打出一组 VOLLEY_SIZE 颗
##     慢速子弹（间隔 VOLLEY_INTERVAL，±VOLLEY_SPREAD_DEG 小扇形错开，
##     速度 BULLET_SPEED=110，低于玩家子弹 320 与 Boss 子弹 200）
##   - 施法时施法水晶短暂增亮（self_modulate 视觉反馈）
##   - 受击/死亡/掉落/音效全部复用 enemy.gd
## =============================================================================
extends Enemy
class_name RangedEnemy

# ---------- 远程怪行为常量 ----------
## 两次连射之间的冷却（秒）
const ATTACK_CD := 4.0
## 射击射程（像素）：距玩家超过该值不开火（原 400 的 2/3）
const SHOOT_RANGE := 267.0
## 最小交战距离（像素）：追击时距玩家小于该值停止接近
const MIN_COMBAT_DIST := 120.0
## 子弹飞行速度（像素/秒）——大幅下调（慢速弹）
const BULLET_SPEED := 60.0
## 一组连射的子弹数量
const VOLLEY_SIZE := 2
## 两颗子弹的发射间隔（秒）
const VOLLEY_INTERVAL := 0.25
## 两颗子弹的扇形偏移角（度）
const VOLLEY_SPREAD_DEG := 8.0
## 单颗子弹伤害
const BULLET_DAMAGE := 0.5
## 施法增亮持续时长（秒）
const CAST_FLASH_TIME := 0.15

## 子弹场景（慢速青色弹）
const RANGED_BULLET_SCENE: PackedScene = preload("res://scene/ranged_bullet.tscn")

# ---------- 运行时状态 ----------
## 距下一组连射的冷却剩余时间（秒）
var _attack_cooldown: float = 0.0
## 本组连射剩余未发射的子弹数
var _volley_remaining: int = 0
## 本组连射已发射的子弹数（用于 ±8° 交替偏移）
var _volley_shots_fired: int = 0
## 距下一颗子弹的等待时间（秒）
var _volley_timer: float = 0.0
## 施法增亮剩余时间（秒）
var _cast_flash_timer: float = 0.0


# =============================================================================
# 生命周期（在基类移动逻辑之上叠加远程行为）
# =============================================================================

## 每物理帧：先走基类移动/受击/死亡逻辑，存活时再推进连射与施法闪光
func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if is_dead:
		animated_sprite.self_modulate = Color.WHITE
		return
	_update_cast_flash(delta)
	_update_attack(delta)


# =============================================================================
# 移动：保持距离感
# =============================================================================

## 覆写移动方向：追击且距玩家过近时返回零向量（停止接近，保持 MIN_COMBAT_DIST
## 的"安全距离"站桩施法）；其余情况完全复用基类导航/滑墙/巡逻逻辑
func _compute_move_direction(delta: float, target_pos: Vector2) -> Vector2:
	if nav_mode == NavMode.CHASE_PLAYER:
		var player: Player = _find_player()
		if player != null and global_position.distance_to(player.global_position) < MIN_COMBAT_DIST:
			return Vector2.ZERO
	return super._compute_move_direction(delta, target_pos)


# =============================================================================
# 射击
# =============================================================================

## 攻击循环：连射进行中按间隔补射；空闲时走冷却，玩家在射程内且冷却完毕才开火
func _update_attack(delta: float) -> void:
	delta *= get_attack_rate_scale()
	if is_attack_suppressed():
		_volley_remaining = 0
		return
	if _volley_remaining > 0:
		_volley_timer -= delta
		if _volley_timer <= 0.0:
			_fire_next_bullet()
		return
	var player: Player = _find_player()
	if player == null or player.current_hp <= 0:
		return
	_attack_cooldown = maxf(_attack_cooldown - delta, 0.0)
	if _attack_cooldown > 0.0:
		return
	if global_position.distance_to(player.global_position) > SHOOT_RANGE:
		return
	_begin_volley()


## 开始一组连射：重置冷却与连射状态，下一物理帧实际出膛时再播放施法音效
func _begin_volley() -> void:
	_attack_cooldown = ATTACK_CD
	_volley_remaining = VOLLEY_SIZE
	_volley_shots_fired = 0
	_volley_timer = 0.0


## 发射本组下一颗子弹：朝玩家方向 ±8° 交替偏移；还有余弹则排定 0.25s 后的下一颗
func _fire_next_bullet() -> void:
	var player: Player = _find_player()
	if player == null or player.current_hp <= 0:
		_volley_remaining = 0
		return
	var base_dir: Vector2 = global_position.direction_to(player.global_position)
	var spread_deg: float = VOLLEY_SPREAD_DEG
	if _volley_shots_fired % 2 == 1:
		spread_deg = -VOLLEY_SPREAD_DEG
	_spawn_bullet(base_dir.rotated(deg_to_rad(spread_deg)))
	_volley_shots_fired += 1
	_volley_remaining -= 1
	if _volley_remaining > 0:
		_volley_timer = VOLLEY_INTERVAL


## 实例化一颗慢速子弹到当前场景，初始化方向与伤害
func _spawn_bullet(shoot_dir: Vector2) -> void:
	var bullet: RangedBullet = RANGED_BULLET_SCENE.instantiate() as RangedBullet
	bullet.hostile_source_ref = weakref(self)
	if bullet == null:
		return
	var spawn_parent: Node = get_tree().current_scene
	if spawn_parent == null:
		return
	spawn_parent.add_child(bullet)
	bullet.global_position = global_position
	bullet.speed = BULLET_SPEED
	bullet.setup(shoot_dir, resolve_outgoing_damage(BULLET_DAMAGE))
	_show_release(shoot_dir)
	if _volley_shots_fired == 0:
		_play_sfx(AudioManager.SFX_SHOOT, -12.0)
	_cast_flash_timer = CAST_FLASH_TIME
	_update_cast_flash(0.0)


# =============================================================================
# 视觉：施法闪光
# =============================================================================

## 施法增亮：开火瞬间把精灵整体调亮偏青，随后先快后慢回落到白色
func _update_cast_flash(delta: float) -> void:
	if _cast_flash_timer <= 0.0:
		return
	_cast_flash_timer = maxf(_cast_flash_timer - delta, 0.0)
	if _cast_flash_timer <= 0.0:
		animated_sprite.self_modulate = Color.WHITE
		return
	var t: float = _cast_flash_timer / CAST_FLASH_TIME
	animated_sprite.self_modulate = Color.WHITE.lerp(Color(1.7, 1.77, 1.9), t * t)


## 一组连射与施法闪光尚未结束时不换队员。
func _target_action_locked() -> bool:
	return _volley_remaining > 0 or _cast_flash_timer > 0.0 or super._target_action_locked()
