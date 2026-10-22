## =============================================================================
## pixel_fx_emitter.gd — 程序化像素特效的「粒子层」数值
## =============================================================================
## 每个粒子层生成一个一次性 CPUParticles2D：碎屑、火星、烟团、源石碎晶……
## 粒子尺寸是整数像素方块/菱形/拖尾，颜色走恒定插值色阶，并用 fixed_fps
## 做步进运动（关闭插值），在低分辨率层里落点永远是整像素。
## =============================================================================
extends Resource
class_name PixelFxEmitter

## 发射数量（按生成尺寸在 PixelFxPreset.amount_scale_limit 范围内缩放）。
@export var amount: int = 12
## 相对特效生成时刻的延迟（秒）。
@export var delay: float = 0.0
## 粒子寿命（秒）。
@export var lifetime: float = 0.5
## 寿命随机比例（0~1）。
@export_range(0.0, 1.0) var lifetime_random: float = 0.4
## 出生圆半径（世界像素，随尺寸缩放）。
@export var emission_radius: float = 2.0
## 发射中心方向（随特效 rotation 一起旋转）。
@export var direction: Vector2 = Vector2.UP
## 半张角（度）。180 = 全向。
@export_range(0.0, 180.0) var spread: float = 180.0
## 初速度范围（世界像素/秒，随尺寸缩放）。
@export var speed_min: float = 30.0
@export var speed_max: float = 90.0
## 重力（世界像素/秒²），烟可以给负 Y 让它上飘。
@export var gravity: Vector2 = Vector2.ZERO
## 线性阻尼（世界像素/秒²）。
@export var damping: float = 60.0
## 像素尺寸范围（整数像素倍率）。
@export var size_min: float = 1.0
@export var size_max: float = 2.0
## 寿命→颜色的色阶（恒定插值）。
@export var ramp: Gradient = null
## square=方块；diamond=3px 菱形碎晶；streak=沿速度拉长的 1×3 拖尾
@export_enum("square", "diamond", "streak") var sprite: int = 0
## 步进帧率；0 = 每帧平滑。
@export var frame_rate: float = 15.0
## 同一特效内的绘制先后。
@export var z_offset: int = 1
