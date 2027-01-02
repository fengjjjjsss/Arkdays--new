## ===== 震荡弹的青白压力浪 =====
## 拾取当帧已经结算，前缘只说明影响范围。贴图沿用道具半径，不再绘制实心中心或外伸辐条。
extends "res://scene/effects/strike_fields.gd"
class_name ShockwaveFx

## 与资源保持兼容，未挂配置时使用脚本默认值。
@export var config: FxConfig

## 总时长（秒）≈16 帧 @60fps
var duration: float = 0.26
## 弹出段 / 扩张段的分界（占总时长的比例）
var pop_ratio: float = 0.15
## 旧配置保留环线宽，现由图集控制各段浪尖的厚薄。
var ring_width: int = 2
var ring_width_pop: int = 3
## 旧配置仍可读写，辐条和中心亮斑已由浪片取代。
var spoke_length: int = 5
var spoke_width: int = 2
## 配色（与危险橙/进度黄/出口青/HUD 红心都不撞）
var ring_color: Color = Color(0.184, 0.831, 1.0, 1.0)        # #2FD4FF
var ring_highlight: Color = Color(0.874, 0.969, 1.0, 1.0)    # #DFF7FF
var core_color: Color = Color(0.874, 0.969, 1.0, 0.55)

## 最终半径（px）：由 Player 按 PickupConfig.shockwave_radius 传入，
## 环精确停在这个半径上，"蓝环 = 我打到的范围"是可学习的
var radius: float = 72.0

var _elapsed: float = 0.0


## 以最近邻绘制地面压力浪。
func _ready() -> void:
	add_to_group(&"shockwave_fx")
	super._ready()
	if _surface != null:
		_surface.z_index = 1
	_apply_config()


## 显式挂了配置就以资源为准；没挂则保持脚本内默认值（与重构前逐帧一致）
func _apply_config() -> void:
	if config == null:
		return
	duration = config.duration
	pop_ratio = config.pop_ratio
	ring_width = config.ring_width
	ring_width_pop = config.ring_width_pop
	spoke_length = config.spoke_length
	spoke_width = config.spoke_width
	ring_color = config.ring_color
	ring_highlight = config.ring_highlight
	core_color = config.core_color


## 生命周期只决定视觉进度，不影响拾取时的伤害。
func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= duration:
		queue_free()
		return
	queue_redraw()


## 在弹出段末端准确接到 45%，满径后留出短暂的熄灭时间。
func front_radius(t: float) -> float:
	var split: float = clampf(pop_ratio, 0.01, 0.90)
	var finish: float = split + (1.0 - split) * 0.71
	if t < split:
		return radius * 0.45 * maxf(t, 0.0) / split
	return radius * lerpf(0.45, 1.0, clampf((t - split) / (finish - split), 0.0, 1.0))


## 边界先熄灭，最后两格只留内侧被撕开的残片。
func _paint_surface(canvas: Node2D) -> void:
	if duration <= 0.0 or _elapsed >= duration:
		return
	var t: float = clampf(_elapsed / duration, 0.0, 1.0)
	var reach: float = front_radius(t)
	if reach <= 0.0:
		return
	var split: float = clampf(pop_ratio, 0.01, 0.90)
	var phase: float = maxf(0.0, (t - split) / (1.0 - split))
	var pose: int = floori(phase * 10.0) + 2 if t >= split else floori(t * 2.0 / split)
	var tint: Color = ring_highlight.lerp(ring_color, 0.12 * phase)
	tint.a *= 1.0 - smoothstep(0.68, 1.0, phase)
	paint(canvas, reach, WAVE, clampi(pose, 0, 11), tint)
