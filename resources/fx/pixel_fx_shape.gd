## =============================================================================
## pixel_fx_shape.gd — 程序化像素特效的「着色器形状层」数值
## =============================================================================
## 一个形状层 = 一块由 scene/effects/shaders/pixel_fx_shape.gdshader 逐像素计算的热度场，
## 热度再查 ramp（恒定插值的 Gradient）得到固定色阶，所以结果天然是硬边像素块。
## 形状层画进 PixelFxLayer 的低分辨率 SubViewport（1 纹素 = 1 世界像素），
## 镜头放大后与角色像素严格对齐。
##
## 新特效通常只需要复制一份 resources/fx/pixel/*.tres，改这里的数值即可。
## =============================================================================
extends Resource
class_name PixelFxShape

## fireball=噪声火球；crystal=源石星芒；ring=冲击波环；flash=起爆白闪；beam=沿 +X 的激光束；
## crescent=沿 +X 飞出的月牙剑气；column=向上（-Y）延伸的火焰柱/龙卷（双螺旋 + 上卷火舌 + 火星）；
## ground_flame=地火喷发（自地面窜起、撕成几条火舌后塌缩，地面留焦痕；height 为最高火高）
@export_enum("fireball", "crystal", "ring", "flash", "beam", "crescent", "column", "ground_flame") var mode: int = 0
## 设计半径（世界像素）。beam 模式下是光束半宽。生成时按 PixelFx 传入尺寸等比缩放。
@export var radius: float = 16.0
## 相对特效生成时刻的延迟（秒）。
@export var delay: float = 0.0
## 本层持续时间（秒）。
@export var duration: float = 0.45
## 扩张段占本层时长的比例（0~1），之后保持半径只做冷却。
@export_range(0.01, 1.0) var grow: float = 0.25
## 热度→颜色的色阶。务必使用恒定插值（interpolation_mode = CONSTANT），第一个色标应为全透明。
@export var ramp: Gradient = null
## 噪声颗粒尺寸（世界像素），越大团块越大。
@export var noise_scale: float = 5.0
## 噪声对热度的扰动强度。
@export var noise_amount: float = 0.6
## 噪声流动速度（每单位进度滚动的噪声格数）。
@export var noise_speed: float = 1.5
## 火球在生命周期内上浮的距离（相对半径的比例）。
@export var rise: float = 0.25
## crystal 模式的星芒数量。
@export var spikes: int = 4
## ring / crescent 模式的环宽（世界像素）。
@export var ring_width: float = 3.0
## crescent 模式的张角（度）。
@export var arc_degrees: float = 110.0
## ring 模式的扩张曲线指数：1 = 匀速（与按时间线性扩张的判定圈严格一致），>1 = 先快后慢。
@export var ring_power: float = 2.2
## column / ground_flame 模式的柱高（世界像素，随尺寸缩放）。
@export var height: float = 0.0
## 冷却曲线指数：越大越快熄灭。
@export var cool_power: float = 1.4
## 动画步进帧率（像素动画常用 12~15fps 的“一拍二”）。0 = 每帧平滑。
@export var frame_rate: float = 15.0
## 同一特效内的绘制先后（大的盖在上面）。
@export var z_offset: int = 0
