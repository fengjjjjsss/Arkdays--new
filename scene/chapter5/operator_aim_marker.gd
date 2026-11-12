## ===== 能天使远距离瞄准射击：瞄准方框抖动收拢锁定，长弹从天而降 =====
## 方框外观与庞贝定点爆炸（BombMarker）相同：一格大小的橙色四角L形描边加中心小点。
## 锁定阶段方框跟随目标并快速微调，收拢到目标脚下（四框不完全重合）；锁定后落点冻结，
## 长弹从上方落下，落地瞬间对落点半径内的我方单位结算一次伤害。不需要视线（从天而降）。
## Boss眩晕、死亡或离场时撤回仍在锁定阶段的方框；已冻结落点的长弹照常落下。
extends Node2D

const MARK_COLOR: Color = Color(1.0, 0.55, 0.1, 1.0) ## 与 BombMarker 同色。
const DOT_COLOR: Color = Color(1.0, 0.9, 0.4, 1.0)
const BULLET_CORE: Color = Color(1.0, 0.98, 0.86)
const BULLET_LIGHT: Color = Color(1.0, 0.9, 0.52)
const BULLET_DEEP: Color = Color(0.96, 0.66, 0.2)
const JITTER_SECONDS: float = 0.06 ## 锁定阶段方框每次微调的间隔。
const JITTER_PIXELS: float = 2.5 ## 微调幅度上限，随锁定进度收敛到0。
const DROP_HEIGHT: float = 80.0 ## 长弹起落高度。
const BULLET_LENGTH: float = 14.0 ## 长弹弹身长度。
const IMPACT_SECONDS: float = 0.12 ## 落地后方框保留的闪光时长（纯显示）。

var target_ref: WeakRef = null ## 锁定目标。
var source_ref: WeakRef = null ## 发射者（能天使），用于伤害光环与撤回。
var start_offset: Vector2 = Vector2.ZERO ## 出现时相对目标的偏移。
var final_offset: Vector2 = Vector2.ZERO ## 锁定后相对目标的偏移（四框不完全重合）。
var lock_seconds: float = 1.0
var fall_seconds: float = 0.25
var hit_radius: float = 6.0
var damage: float = 1.5
var damage_kind: StringName = &"projectile"
var phase: StringName = &"lock" ## lock / fall / done
var hits: int = 0 ## 实际命中单位数（测试读取）。
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _clock: float = 0.0
var _anchor: Vector2 = Vector2(INF, INF) ## 目标最近一次的位置；目标失效后停在此处。
var _jitter: Vector2 = Vector2.ZERO
var _jitter_left: float = 0.0

## 入树：记录目标初始位置，首帧就画在正确位置。
func _ready() -> void:
	rng.randomize()
	z_index = 5
	_follow_target()
	global_position = (_anchor + start_offset).round()
	queue_redraw()

## 锁定 → 下落 → 落地闪光 → 释放。
func _physics_process(delta: float) -> void:
	_clock += delta
	match phase:
		&"lock":
			_follow_target()
			var t: float = clampf(_clock / maxf(lock_seconds, 0.01), 0.0, 1.0)
			_jitter_left -= delta
			if _jitter_left <= 0.0:
				_jitter_left = JITTER_SECONDS
				_jitter = Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * JITTER_PIXELS
			var eased: float = 1.0 - (1.0 - t) * (1.0 - t)
			global_position = (_anchor + start_offset.lerp(final_offset, eased) + _jitter * (1.0 - t)).round()
			if _clock >= lock_seconds:
				phase = &"fall"
				_clock = 0.0
				global_position = (_anchor + final_offset).round()
		&"fall":
			if _clock >= fall_seconds:
				_land()
				phase = &"done"
				_clock = 0.0
		_:
			if _clock >= IMPACT_SECONDS:
				queue_free()
				return
	queue_redraw()

## 读取目标当前位置；目标失效时停在最后位置。
func _follow_target() -> void:
	var target: Node2D = target_ref.get_ref() as Node2D if target_ref != null else null
	if is_instance_valid(target) and target.is_inside_tree():
		_anchor = target.global_position
	elif not _anchor.is_finite():
		_anchor = global_position

## 撤回：只撤销仍在锁定阶段的方框，已冻结落点的长弹照常落下。
func cancel() -> void:
	if phase == &"lock" and not is_queued_for_deletion():
		queue_free()

## 落地：落点半径内每名存活我方单位结算一次。
func _land() -> void:
	var source: Node = source_ref.get_ref() as Node if source_ref != null else null
	for node: Node in get_tree().get_nodes_in_group(&"player") + get_tree().get_nodes_in_group(&"chapter4_support"):
		if not _alive(node) or (node as Node2D).global_position.distance_to(global_position) > hit_radius:
			continue
		hits += 1
		if is_instance_valid(source) and source.has_method("_hit_unit") and source.get("is_dead") != true:
			source.call("_hit_unit", node, damage, damage_kind)
		elif node.has_method("take_unit_damage"):
			node.call("take_unit_damage", damage, damage_kind, "enemy")
		elif node.has_method("receive_attack"):
			node.call("receive_attack", damage, damage_kind, null)
	OperatorBossFx.burst(self, &"hit_sniper", global_position, Vector2.DOWN, IMPACT_SECONDS)

## 存活、未倒地的二维单位。
func _alive(node: Variant) -> bool:
	if not is_instance_valid(node) or not node is Node2D:
		return false
	var unit: Node2D = node as Node2D
	if not unit.is_inside_tree() or unit.is_queued_for_deletion() or unit.get("is_dead") == true or unit.get("is_downed") == true:
		return false
	return unit.get("current_hp") == null or float(unit.get("current_hp")) > 0.0

## 四角方框（同庞贝定点爆炸）；下落阶段叠加从天而降的长弹。
func _draw() -> void:
	var s: float = 7.0
	var corner: float = 4.0
	var alpha: float = 1.0 if phase != &"done" else 1.0 - clampf(_clock / IMPACT_SECONDS, 0.0, 1.0)
	var color: Color = Color(MARK_COLOR, alpha)
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			var tip: Vector2 = Vector2(sx * s, sy * s)
			draw_line(tip, tip - Vector2(sx * corner, 0.0), color, 1.5)
			draw_line(tip, tip - Vector2(0.0, sy * corner), color, 1.5)
	draw_rect(Rect2(-1.5, -1.5, 3.0, 3.0), Color(DOT_COLOR, alpha))
	if phase != &"fall":
		return
	var t: float = clampf(_clock / maxf(fall_seconds, 0.01), 0.0, 1.0)
	var tip_y: float = roundf(-DROP_HEIGHT * (1.0 - t * t))
	for row: int in range(int(BULLET_LENGTH)):
		var y: float = tip_y - float(row)
		var core: Color = BULLET_CORE if row < 4 else BULLET_LIGHT if row < 9 else BULLET_DEEP
		draw_rect(Rect2(Vector2(0.0, y), Vector2.ONE), core)
		if row >= 2 and row < 10:
			draw_rect(Rect2(Vector2(-1.0, y), Vector2.ONE), Color(BULLET_LIGHT, 0.55))
			draw_rect(Rect2(Vector2(1.0, y), Vector2.ONE), Color(BULLET_LIGHT, 0.55))
	for trail: int in range(1, 4):
		draw_rect(Rect2(Vector2(0.0, tip_y - BULLET_LENGTH - float(trail * 3)), Vector2.ONE), Color(BULLET_LIGHT, 0.6 - 0.18 * float(trail)))
