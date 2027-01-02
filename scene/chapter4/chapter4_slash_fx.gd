## ===== 共用月牙斩光，按原来的进度逐帧展开与擦除 =====
## 由房间低分辨率层按世界像素绘制，没有特效层时在自身绘制。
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
	z_index = PixelFxLayer.STRIKE_Z
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for property: Dictionary in actor.get_property_list():
		_has_dead = _has_dead or property["name"] == "is_dead"
		_has_status = _has_status or property["name"] == "status"
	_proxy = PixelFx.proxy_for(self, palette_for(_tint), &"strike")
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

## 冲刺锁定真实方向，银白剑锋与碎尾共用六帧画稿。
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

## 按原有刃首与刃尾时钟定向，根部的缺口和飞白均画在帧内。
func _render() -> void:
	var progress: float = clampf(_elapsed / _duration, 0.0, 1.0)
	if _thrust_length > 0.0:
		_draw_thrust(progress)
		return
	var span: Vector2 = angular_span(progress)
	span.x = maxf(span.x, clampf((progress - 0.25) / 0.75, 0.0, 1.0))
	var width: float = (span.y - span.x) * PI
	if width < 0.01:
		return
	var facing: float = _direction.angle() + PI * (0.5 * (span.x + span.y) - 0.5)
	var steel: int = StrikeArt.Blade.STEEL
	if _tint == BLUE_WHITE:
		steel = StrikeArt.Blade.BLUE_STEEL
	elif _tint == GREEN_WHITE:
		steel = StrikeArt.Blade.GREEN_STEEL
	## 宽刃从峰值开始退色，仍按既有角度与半径收刀。
	var opacity: float = _tint.a * (1.0 - 0.56 * smoothstep(0.60, 1.0, progress))
	StrikeArt.blade(_canvas(), steel, StrikeArt.blade_pose(width),
		_radius, facing, Vector2.ZERO, Color(_tint, opacity))

## 冲刺剑锋沿真实朝向，后方碎尾逐层缩短，不创建任何碰撞体。
func _draw_thrust(progress: float) -> void:
	var head: float = _thrust_length * clampf(progress / 0.25, 0.0, 1.0)
	var tail: float = lerpf(-24.0, _thrust_length, clampf((progress - 0.25) / 0.75, 0.0, 1.0))
	if head - tail < 0.1:
		return
	var frame: int = mini(5, int(progress * 6.0))
	var width: float = 18.0 * (1.0 - progress * 0.70)
	StrikeArt.thrust(_canvas(), StrikeArt.Thrust.SILVER, frame, _direction * tail,
		Vector2(head - tail, width), _direction.angle(), (1.0 - progress) * 0.9)
