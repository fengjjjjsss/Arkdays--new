## =============================================================================
## shockwave_fx.gd — 震荡弹的冲击波（与"爆炸"在视觉上必须能一眼区分）
## =============================================================================
## 为什么单独做：原本 `Player._spawn_shockwave_visual()` 直接复用
## `explosion_frames.tres`（橙色、实心、向上不规则的爆炸帧），与自爆虫、
## Boss 预警爆炸是同一素材，玩家会把"我放的清场手段"误读成"有东西炸了"。
##
## 区分手段（三条同时成立，且都不依赖新素材）：
##   1. 形状：空心环 + 8 根外指辐条；中心完全透明（爆炸是实心团块）
##   2. 颜色：青蓝 #2FD4FF 高光 #DFF7FF —— 与危险橙 #FF591F / 进度黄 #FFBF33
##      色相相距 ≥37°，永远不与爆炸撞色
##   3. 动线：环从 0 高速弹出到精确等于 config.shockwave_radius 即停，
##      是"范围可视化"；爆炸帧是原地播放的贴图动画
##
## 像素风要点（zoom 1.5 非整数缩放）：线宽一律 2~3 整数像素，圆环用逐像素
## 矩形拼（中点圆算法），不用 1px / 1.5px 的 draw_arc —— 非整数缩放下会粗细不均。
## 世界层 z_index=1（地面 0 / 出口 4 / 爆炸 5~6），力场也是 1。
## =============================================================================
extends Node2D
class_name ShockwaveFx

## 可调数值住在资源里：`resources/fx/shockwave.tres`（在 Godot 里双击即可改，
## 不必碰这个脚本）。没挂配置时，下面每个成员的默认值就是重构前的 const 值，
## 所以「不挂配置」与重构前逐帧一致。
@export var config: FxConfig

## 总时长（秒）≈16 帧 @60fps
var duration: float = 0.26
## 弹出段 / 扩张段的分界（占总时长的比例）
var pop_ratio: float = 0.15
## 环线宽（整数像素）
var ring_width: int = 2
var ring_width_pop: int = 3
## 辐条长度与宽度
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


func _ready() -> void:
	add_to_group(&"shockwave_fx")
	# 高于地面与力场，低于爆炸特效与出口，避免盖住爆炸信息
	z_index = 1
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


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= duration:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	var t: float = clampf(_elapsed / duration, 0.0, 1.0)
	var fade: float = 1.0 - t
	# 弹出段：0 → 0.45R 快速硬弹出；扩张段：线性到 1.0R（不用 ease-out，会糊）
	var open: float = t / pop_ratio if t < pop_ratio else 0.45 + (t - pop_ratio) / (1.0 - pop_ratio) * 0.55
	var current_radius: float = maxf(radius * open, float(ring_width))
	var width: int = ring_width_pop if t < pop_ratio else ring_width
	var ring_alpha: float = fade if t < pop_ratio + 0.35 else fade * 0.6
	_draw_ring(current_radius, width, Color(ring_color.r, ring_color.g, ring_color.b, ring_alpha))
	# 内侧残影环（第二道），只在后半程出现
	if t > 0.5:
		var ghost_alpha: float = (1.0 - t) * 0.35
		var ghost: Color = Color(ring_highlight.r, ring_highlight.g, ring_highlight.b, ghost_alpha)
		_draw_ring(current_radius * 0.82, ring_width, ghost)
	# 8 根外指辐条
	var spoke_alpha: float = fade * 0.9
	var spoke_color: Color = Color(ring_highlight.r, ring_highlight.g, ring_highlight.b, spoke_alpha)
	for index: int in range(8):
		var direction: Vector2 = Vector2.RIGHT.rotated(TAU * float(index) / 8.0)
		var start: Vector2 = direction * (current_radius + 1.0)
		var end: Vector2 = direction * (current_radius + float(spoke_length))
		draw_line(start, end, spoke_color, float(spoke_width))
	# 中心极小的实心亮斑（半径小、快速消失；与爆炸的"实心大团"完全不同量级）
	var core: float = radius * 0.16 * fade
	if core > 1.0:
		draw_circle(Vector2.ZERO, core, Color(core_color.r, core_color.g, core_color.b, core_color.a * fade))


## 逐像素圆环：按整数像素画小方块，保证非整数缩放下粗细一致。
## 采样点数按半径自适应但封顶 160：再密也只影响 0.26 秒内的绘制开销，
## 对像素风观感没有收益。
func _draw_ring(ring_radius: float, width: int, color: Color) -> void:
	if ring_radius <= 0.0:
		return
	var half: int = int(width / 2)
	for offset: int in range(half + 1):
		var r: float = ring_radius - float(offset)
		var steps: int = clampi(int(r * 4.0), 24, 160)
		for index: int in range(steps):
			var angle: float = TAU * float(index) / float(steps)
			var point: Vector2 = Vector2(cos(angle), sin(angle)) * r
			draw_rect(Rect2(point - Vector2(0.5, 0.5), Vector2.ONE), color)
