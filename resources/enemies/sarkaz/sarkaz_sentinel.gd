## ===== 萨卡兹哨兵：不灭旗帜的持旗者 =====
## 只站在旗边、不移动、不攻击；强化、交接与波次门槛都由不灭旗帜房间调度。
## 动作图集（96x88 格）：idle 持旗待机、pulse 举旗强化、death 倒下；最后的哨兵另有插旗跪地的 kneel。
extends Enemy

## ===== 信号与参数 =====

signal fallen(sentinel: Enemy) ## 致命一击后、基类死亡流程之前通知房间（此时生命已归零）。

const EMERGE_SECONDS: float = 0.6 ## 从旗旁浮现的淡入时长。
const PULSE_TINT: Color = Color(0.55, 1.35, 1.2, 1.0) ## 缺少 pulse 动作时的青绿亮闪。
const DISPLAY_SCALE: float = 0.8 ## 图集显示倍率：比普通萨卡兹兵高大一圈，旗帜高出头顶。
const FOOT_OFFSET_Y: float = -20.0 ## 图集偏移（纹素）：格内脚底基线落在原点下方约11世界像素（碰撞圈下沿）。
const BODY_OFFSET_X: float = -4.0 ## 萨卡兹哨兵身体中线相对格中心的纹素偏移。
const LAST_BODY_OFFSET_X: float = -6.0 ## 最后的哨兵身体中线相对格中心的纹素偏移。
var pact: Array[Enemy] = [] ## 血契护卫，不含交接护旗兵。
var pact_left: float = 0.0
var pact_cd: float = 5.0
var exposed_left: float = 0.0
@export var last_sentinel: bool = false ## 最后的哨兵：强化幅度更大，死后插旗跪地。

## ===== 生命周期 =====

## 持旗者原地站定，入场时从透明浮现。
func _ready() -> void:
	super._ready()
	set_meta(&"sentinel_unit", true)
	velocity = Vector2.ZERO
	_play_idle()
	modulate.a = 0.0
	var tween: Tween = create_tween()
	tween.tween_property(self, "modulate:a", 1.0, EMERGE_SECONDS)

## 持旗者图集按固定倍率显示，身体中线对齐节点原点、脚底对齐碰撞圈下沿。
func _apply_sprite_density() -> void:
	animated_sprite.scale = Vector2.ONE * DISPLAY_SCALE
	animated_sprite.offset = Vector2(LAST_BODY_OFFSET_X if last_sentinel else BODY_OFFSET_X, FOOT_OFFSET_Y)

## 任何导航目标都不产生位移。
func _compute_move_direction(_delta: float, _target_pos: Vector2) -> Vector2:
	return Vector2.ZERO

## 持旗者不被击退，旗边站位保持不变。
func knock_back(_direction: Vector2, _distance: float) -> void:
	pass

## 区域支援的击退入口同样无效。
func apply_knockback(_direction: Vector2, _distance: float) -> void:
	pass

## 身体接触不造成伤害。
func _on_touch_body_entered(_body: Node2D) -> void:
	pass

## 先通知房间（Boss掉落按未进入死亡态结算），再走基类死亡动画与释放。
func _die() -> void:
	if is_dead:
		return
	_clear_pact()
	fallen.emit(self)
	super._die()

## ===== 表现 =====

## 播放待机：有 idle 动作就循环播放，否则定格第一帧。
func _play_idle() -> void:
	var frames: SpriteFrames = animated_sprite.sprite_frames
	if frames != null and frames.has_animation(&"idle"):
		animated_sprite.play(&"idle")
		return
	animated_sprite.stop()
	animated_sprite.frame = 0

## 强化时举旗：有 pulse 动作播放一次后回到待机；缺省时只做一次青色亮闪。
func play_pulse() -> void:
	if is_dead:
		return
	var frames: SpriteFrames = animated_sprite.sprite_frames
	if frames != null and frames.has_animation(&"pulse"):
		frames.set_animation_loop(&"pulse", false)
		animated_sprite.play(&"pulse")
		await animated_sprite.animation_finished
		if is_instance_valid(self) and not is_dead and animated_sprite.animation == &"pulse":
			_play_idle()
		return
	var tween: Tween = create_tween()
	tween.tween_property(animated_sprite, "self_modulate", PULSE_TINT, 0.12)
	tween.tween_property(animated_sprite, "self_modulate", Color.WHITE, 0.3)

## ===== 血契 =====

## 只从现存可行动的小兵中订约，缺员时等待下一批。
func advance_pact(delta: float, candidates: Array[Enemy]) -> void:
	pact_cd -= delta
	exposed_left = maxf(0.0, exposed_left - delta)
	if pact_left > 0.0:
		pact_left -= delta
		if pact_left <= 0.0:
			_clear_pact()
	if pact_cd <= 0.0 and not is_stunned() and candidates.size() >= 2:
		pact_cd = 16.0
		pact_left = 8.0
		play_pulse()
		for guard: Enemy in candidates.slice(0, 2):
			pact.append(guard)
			guard.set_meta(&"battle_priority", true)
			guard.set_meta(&"pact_holder", weakref(self))
			guard.apply_effect_speed(&"blood_pact", 1.2, 1.0, 8.0)
			PixelFx.shockwave(self, guard.global_position, 18.0)
	queue_redraw()

## 在护卫死亡帧执行反噬；最后一名断契触发易伤，正常到期不反噬。
func guard_fell(guard: Enemy) -> void:
	if guard not in pact or is_dead:
		return
	_unlink(guard)
	pact.erase(guard)
	PixelFx.shockwave(self, global_position, 32.0)
	if pact.is_empty():
		exposed_left = 2.0
		pact_left = 0.0
	current_hp = maxf(0.0, current_hp - float(max_hp) * 0.05)
	if current_hp <= 0.0:
		_die()

## 先结算防御，再将一半平分给存活的护卫，避免重复减防。
func _apply_resolved_damage(reduced: float, source: Player = null, damage_kind: StringName = &"direct") -> void:
	if is_dead or reduced <= 0.0:
		return
	var alive: Array[Enemy] = []
	for guard: Enemy in pact:
		if is_instance_valid(guard) and not guard.is_dead and not guard.is_queued_for_deletion():
			alive.append(guard)
	if alive.is_empty():
		super._apply_resolved_damage(reduced * (1.5 if exposed_left > 0.0 else 1.0), source, damage_kind)
		return
	super._apply_resolved_damage(reduced * 0.5, source, damage_kind)
	for guard: Enemy in alive:
		guard._apply_resolved_damage(reduced * 0.5 / float(alive.size()), null, damage_kind)

## 清除护卫标识与单独的移速增益。
func _unlink(guard: Enemy) -> void:
	if not is_instance_valid(guard):
		return
	guard.remove_meta(&"battle_priority")
	guard.remove_meta(&"pact_holder")
	guard._effect_speeds.erase(&"blood_pact")

## 到期或倒下时释放所有连线。
func _clear_pact() -> void:
	for guard: Enemy in pact:
		_unlink(guard)
	pact.clear()
	pact_left = 0.0
	queue_redraw()

## 红金血线沿护卫方向流动，断契后显示裂开的护盾。
func _draw() -> void:
	if is_dead:
		return
	var anchor: Vector2 = Vector2(0, -18)
	for guard: Enemy in pact:
		if not is_instance_valid(guard):
			continue
		var end: Vector2 = to_local(guard.global_position) + Vector2(0, -12)
		draw_line(anchor, end, Color("8b103bcc"), 3.0)
		draw_line(anchor, end, Color("ff9971"), 1.0)
		draw_circle(anchor.lerp(end, fmod(pact_left * 1.5, 1.0)), 3.0, Color("fff2b0"))
		draw_arc(end, 10.0, -PI * 0.5, TAU * pact_left / 8.0 - PI * 0.5, 24, Color("ff5555"), 2.0)
	if exposed_left > 0.0:
		for side: float in [-1.0, 1.0]:
			draw_polyline(PackedVector2Array([Vector2(3 * side, -56), Vector2(10 * side, -56), Vector2(10 * side, -49), Vector2(4 * side, -43)]), Color.ORANGE_RED, 2.0)
