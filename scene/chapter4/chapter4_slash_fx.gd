## ===== 共用月牙斩光：角向展开与擦除 =====
## 几何与时序不变；绘制通过 PixelFx.proxy_for() 画进房间的低分辨率特效层，
## 刀缘按世界像素栅格化，淡出层改为 Bayer 抖动（见 docs/assets.md）。
## 没有特效层（测试夹具）时仍画在自身。
extends Node2D
const SILVER: Color = Color(0.76, 0.81, 0.86, 0.88) ## 黑蓑银灰。
const BLUE_WHITE: Color = Color(0.60, 0.86, 1.0, 0.90) ## 陈蓝白。
const GREEN_WHITE: Color = Color(0.66, 1.0, 0.78, 0.90) ## 星熊绿白。
var _thrust_length: float = 0.0 ## 非零时绘制冲刺剑锋拖尾。
var _source: Node2D = null ## 只观察施放者，不结算伤害。
var _direction: Vector2 = Vector2.RIGHT ## 锁定真实命中方向。
var _radius: float = 96.0 ## 刃缘匹配命中半径。
var _tint: Color = SILVER ## 稳定颜色，不整片淡出。
var _duration: float = 0.36 ## 总时长。
var _elapsed: float = 0.0 ## 可暂停时钟。
var _has_dead: bool = false ## 可选字段缓存。
var _has_status: bool = false ## 可选字段缓存。
var _proxy: Node2D = null ## 低分辨率特效层中的绘制代理。

## 命中时创建独立房间节点，原点固定在释放位置。
static func spawn(actor: Node2D, direction: Vector2, radius: float, tint: Color = SILVER, duration: float = 0.36) -> Node2D:
	if not is_instance_valid(actor) or actor.get_parent() == null:
		return null
	var effect: Node2D = (load("res://scene/chapter4/chapter4_slash_fx.gd") as Script).new() as Node2D
	actor.get_parent().add_child(effect)
	effect.call("setup", actor, direction, radius, tint, duration)
	return effect

## 身体之后绘制，不继承角色缩放；普通Node2D也可预览。
func setup(actor: Node2D, direction: Vector2, radius: float, tint: Color = SILVER, duration: float = 0.36) -> void:
	_source = actor
	global_position = actor.global_position
	_direction = direction.normalized() if direction.length_squared() > 0.001 else Vector2.RIGHT
	_radius = maxf(1.0, radius)
	_tint = tint
	_duration = maxf(0.06, duration)
	z_index = 8
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for property: Dictionary in actor.get_property_list():
		_has_dead = _has_dead or property["name"] == "is_dead"
		_has_status = _has_status or property["name"] == "status"
	_proxy = PixelFx.proxy_for(self, palette_for(_tint))
	if _proxy != null:
		_proxy.draw.connect(_render)
	queue_redraw()

## 本刀光会用到的全部颜色，登记进特效层的锁定色板。
static func palette_for(tint: Color) -> PackedColorArray:
	var colors: PackedColorArray = PackedColorArray()
	for layer: int in range(4):
		colors.append(tint.darkened(0.15 + float(layer) * 0.12))
	colors.append(tint.darkened(0.75))
	colors.append(tint.lerp(Color.WHITE, 0.85))
	colors.append(tint.lightened(0.30))
	colors.append(SILVER)
	colors.append(SILVER.lerp(Color.WHITE, 0.7))
	return colors

## 当前绘制目标：特效层代理优先，退回自身。
func _canvas() -> CanvasItem:
	return _proxy if is_instance_valid(_proxy) else self

## 死亡、离场、眩晕、禁攻立即清除；到时释放节点。
func _process(delta: float) -> void:
	if source_cancelled():
		queue_free()
		return
	_elapsed += delta
	if _elapsed >= _duration:
		queue_free()
		return
	queue_redraw()

## 复用Enemy状态契约，避免效果留在被中断攻击之后。
func source_cancelled() -> bool:
	if not is_instance_valid(_source) or _source.is_queued_for_deletion():
		return true
	if _has_dead and bool(_source.get("is_dead")):
		return true
	if _source.has_method("is_attack_suppressed") and bool(_source.call("is_attack_suppressed")):
		return true
	if _has_status:
		var status: Object = _source.get("status") as Object
		if is_instance_valid(status) and status.has_method("is_stunned") and bool(status.call("is_stunned")):
			return true
	return false

## 首端先展开，尾端随后角向追赶，整条半圆不会同时闪现。
func angular_span(progress: float) -> Vector2:
	var head: float = clampf(progress / 0.60, 0.0, 1.0)
	var tail: float = clampf((progress - 0.30) / 0.70, 0.0, 1.0)
	return Vector2(tail, head)

## 冲刺锁定真实方向，细长剑锋与三层尾迹逐渐展开消散。
static func spawn_thrust(actor: Node2D, direction: Vector2, length: float) -> Node2D:
	var effect: Node2D = spawn(actor, direction, 32.0, SILVER, 0.24)
	if effect != null:
		effect.set("_thrust_length", maxf(12.0, length))
	return effect

## 有代理时只同步位置并请求代理重绘（调用方可能在生成后改 global_position）。
func _draw() -> void:
	if is_instance_valid(_proxy):
		_proxy.global_position = global_position.round()
		_proxy.queue_redraw()
		return
	_render()

## 分层月牙分别落后主刃，刃缘展开、尾迹擦除而非整个半圆瞬闪。
func _render() -> void:
	var progress: float = clampf(_elapsed / _duration, 0.0, 1.0)
	if _thrust_length > 0.0:
		_draw_thrust(progress)
		return
	for layer: int in range(3, -1, -1):
		var delay: float = float(layer) * 0.045
		var span: Vector2 = angular_span(clampf(progress - delay, 0.0, 1.0))
		span.x = maxf(span.x, clampf((progress - 0.25) / 0.75, 0.0, 1.0))
		_draw_ribbon(span, _radius - float(layer) * _radius * 0.065, layer)

## 尖端渐细，暗外缘、饱和刀身与近白刃口形成有厚度的刀光。
func _draw_ribbon(span: Vector2, radius: float, layer: int) -> void:
	if span.y - span.x <= 0.003:
		return
	var count: int = maxi(3, ceili((span.y - span.x) * 64.0))
	var edge: PackedVector2Array = PackedVector2Array()
	var inner: PackedVector2Array = PackedVector2Array()
	var seam: PackedVector2Array = PackedVector2Array()
	for index: int in range(count + 1):
		var along: float = lerpf(span.x, span.y, float(index) / float(count))
		var radial: Vector2 = Vector2.from_angle(_direction.angle() - PI * 0.5 + PI * along)
		var taper: float = pow(maxf(0.0, sin(PI * along)), 0.65)
		var width: float = maxf(3.0, radius * (0.14 if layer == 0 else 0.05)) * taper
		edge.append(radial * radius)
		inner.append(radial * (radius - width))
		seam.append(radial * (radius - width * 0.35))
	var blade: PackedVector2Array = edge.duplicate()
	for index: int in range(inner.size() - 1, -1, -1):
		blade.append(inner[index])
	var body: Color = _tint.darkened(0.15 + float(layer) * 0.12)
	body.a = _tint.a * (1.0 if layer == 0 else 0.30 / float(layer))
	var canvas: CanvasItem = _canvas()
	if Geometry2D.triangulate_polygon(blade).size() >= 3:
		canvas.draw_colored_polygon(blade, body)
	if layer == 0:
		var dark: Color = _tint.darkened(0.75)
		dark.a = 0.80
		canvas.draw_polyline(inner, dark, 2.0, false)
		var rim: Color = _tint.lerp(Color.WHITE, 0.85)
		rim.a = 0.98
		canvas.draw_polyline(edge, rim, 1.5, false)
		canvas.draw_polyline(seam, _tint.lightened(0.30), 1.0, false)

## 冲刺剑锋沿真实朝向，后方碎尾逐层缩短，不创建任何碰撞体。
func _draw_thrust(progress: float) -> void:
	var side: Vector2 = _direction.orthogonal()
	var head: float = _thrust_length * clampf(progress / 0.25, 0.0, 1.0)
	var tail: float = lerpf(-24.0, _thrust_length, clampf((progress - 0.25) / 0.75, 0.0, 1.0))
	if head - tail < 0.1:
		return
	for layer: int in range(2, -1, -1):
		var width: float = (4.0 + float(layer) * 2.5) * (1.0 - progress * 0.70)
		var blade: PackedVector2Array = PackedVector2Array([
			_direction * tail, _direction * lerpf(tail, head, 0.35) + side * width,
			_direction * head, _direction * lerpf(tail, head, 0.35) - side * width])
		var color: Color = SILVER.lerp(Color.WHITE, 0.7 if layer == 0 else 0.0)
		color.a = (1.0 - progress) * (0.90 if layer == 0 else 0.18)
		_canvas().draw_colored_polygon(blade, color)
