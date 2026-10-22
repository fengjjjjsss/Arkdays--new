## =============================================================================
## pixel_fx_preset.gd — 一个完整程序化像素特效 = 若干形状层 + 若干粒子层
## =============================================================================
## 生产新特效的流程：复制 resources/fx/pixel/ 里最接近的 .tres，
## 改色阶与数值，然后在代码里 PixelFx.spawn(上下文节点, 预设, 位置, 尺寸)。
## 不需要逐帧绘制，也不需要改脚本。用 scene/pixel_fx_preview.tscn（F6）预览。
## =============================================================================
extends Resource
class_name PixelFxPreset

## 预设名，仅用于调试与预览列表。
@export var id: StringName = &""
## 设计尺寸（世界像素）。生成时传入的尺寸 / base_radius = 整体缩放。
@export var base_radius: float = 16.0
## 着色器形状层。
@export var shapes: Array[PixelFxShape] = []
## 粒子层。
@export var emitters: Array[PixelFxEmitter] = []
## 粒子数量随尺寸缩放的上下限（x=最小倍率，y=最大倍率）。
@export var amount_scale_limit: Vector2 = Vector2(0.5, 2.0)
## 可选音效（经 AudioManager 播放，沿用其限流表）。
@export var sound: AudioStream = null
@export var sound_db: float = -10.0

## 整个特效最晚结束的时间（秒），节点据此自动释放。
func total_duration() -> float:
	var finish: float = 0.0
	for shape: PixelFxShape in shapes:
		if shape != null:
			finish = maxf(finish, shape.delay + shape.duration)
	for emitter: PixelFxEmitter in emitters:
		if emitter != null:
			finish = maxf(finish, emitter.delay + emitter.lifetime * (1.0 + emitter.lifetime_random))
	return finish

## 本预设用到的全部不透明颜色，供合成层的锁定调色板登记。
func palette_colors() -> PackedColorArray:
	var colors: PackedColorArray = PackedColorArray()
	var ramps: Array[Gradient] = []
	for shape: PixelFxShape in shapes:
		if shape != null and shape.ramp != null:
			ramps.append(shape.ramp)
	for emitter: PixelFxEmitter in emitters:
		if emitter != null and emitter.ramp != null:
			ramps.append(emitter.ramp)
	for ramp: Gradient in ramps:
		for color: Color in ramp.colors:
			if color.a > 0.01:
				colors.append(Color(color.r, color.g, color.b, 1.0))
	return colors
