## ===== 钩索表现：直线飞行、枪口跟随与收回 =====
extends Node2D

const REEL_SECONDS: float = 0.16
const HOOK_ART: Texture2D = preload("res://resources/texture/floor5/projectiles/rhodes_grapple_head.png")
const HOOK_SCALE: float = 0.25 ## 与第五层敌人相同的四倍素材密度。
const HOOK_EYELET: float = 3.75 ## 接在钩头后端的金属环上。
const CABLE_EDGE: Color = Color("#555453")
const CABLE_CORE: Color = Color("#101113")
const CABLE_THREAD: Color = Color("#797774")
var _shot: WeakRef = null
var _caster: WeakRef = null
var _muzzle: Vector2 = Vector2.ZERO
var _tip: Vector2 = Vector2.ZERO
var _reel_time: float = 0.0
var _reel_from: Vector2 = Vector2.INF


## 视觉节点与弹体同属房间，收绳不会延长实际命中或拉拽。
func setup(shot: Node2D, caster: Node2D, origin: Vector2) -> void:
	_shot = weakref(shot)
	_caster = weakref(caster)
	_muzzle = origin
	_tip = origin
	z_index = 3
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


## 记住收线起点。反弹与台上位移都能让绳索接着当前画面平滑收回。
func retract() -> void:
	if not _reel_from.is_finite():
		_reel_from = _tip


## 跟随朝向后的枪口。钩头缓和台边落点变动，撞墙、落空及脱钩均收回枪口。
func _process(delta: float) -> void:
	var caster: Node2D = _caster.get_ref() as Node2D
	var firing: bool = is_instance_valid(caster) and caster.get("is_dead") != true and not caster.is_queued_for_deletion()
	if firing:
		var weapon: Node = caster.get("weapon") as Node
		if is_instance_valid(weapon):
			_muzzle = weapon.call("projectile_origin") as Vector2
	var shot: Node2D = _shot.get_ref() as Node2D
	if not _reel_from.is_finite() and firing and is_instance_valid(shot) and not shot.is_queued_for_deletion() and shot.get("reflected") != true:
		var latched: bool = shot.get("_latched") != null
		var blend: float = 1.0 - exp(-42.0 * delta)
		_tip = _tip.lerp(shot.global_position, blend) if latched else shot.global_position
	else:
		retract()
		_reel_time += delta
		var progress: float = clampf(_reel_time / REEL_SECONDS, 0.0, 1.0)
		_tip = _reel_from.lerp(_muzzle, progress * progress * (3.0 - 2.0 * progress))
		if progress >= 1.0:
			queue_free()
			return
	queue_redraw()


## 枪口与钩头后端始终用直线相连，钩头朝向飞行方向。
func _draw() -> void:
	var span: Vector2 = _tip - _muzzle
	var length: float = span.length()
	if length < 0.5:
		return
	var axis: Vector2 = span / length
	if length > HOOK_EYELET:
		_draw_cable(to_local(_muzzle), to_local(_tip - axis * HOOK_EYELET), axis)
	draw_hook(self, _tip, axis)


## 用细黑芯与四分之一世界像素的短纹呈现钢索编织。
func _draw_cable(start: Vector2, finish: Vector2, axis: Vector2) -> void:
	draw_line(start, finish, CABLE_EDGE, 1.25)
	var offset: Vector2 = axis.orthogonal() * 0.125
	draw_line(start + offset, finish + offset, CABLE_CORE, 0.85)
	var length: float = start.distance_to(finish)
	for index: int in range(1, floori(length / 5.0) + 1):
		var point: Vector2 = start + axis * (float(index) * 5.0 - 2.5) - offset * 2.0
		draw_line(point, point + axis * 1.25, CABLE_THREAD, 0.25)


## 正常及反射的钩头共用枪口机械件风格的四倍密度贴图。
static func draw_hook(canvas: Node2D, tip: Vector2, heading: Vector2) -> void:
	canvas.draw_set_transform(canvas.to_local(tip), heading.angle(), Vector2.ONE * HOOK_SCALE)
	canvas.draw_texture(HOOK_ART, -HOOK_ART.get_size() * 0.5)
