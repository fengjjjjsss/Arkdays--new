## ===== 战斗逐帧贴图与世界锚点，仅按游戏时钟选帧 =====
extends RefCounted
class_name StrikeArt

const BLADES: Texture2D = preload("res://resources/fx/strike_blades.png")
const THRUSTS: Texture2D = preload("res://resources/fx/strike_thrusts.png")
const SHARED: Texture2D = preload("res://resources/fx/strike_shared.png")
const PULSES: Texture2D = preload("res://resources/fx/strike_pulses.png")
const IMPACTS: Texture2D = preload("res://resources/fx/strike_impacts.png")

enum Blade { KNIFE, FRENZY, BAYONET, STEEL, CENTURION, ALLY, BLUE_STEEL, GREEN_STEEL }
enum Thrust { NORMAL, BOOSTED, SILVER }
enum Burst { SMALL, LARGE, SOOT, CRYSTAL, DUST, WAKE }
## 原稿每格的首个曝光帧。各行与预设的 frame_rate 配套，首帧在命中时已完整可见。
const CEL_STARTS: Array = [
	[0, 1, 3, 5, 7], [0, 1, 3, 6, 9, 12, 16], [0, 1, 3, 5],
	[0, 1, 2, 3, 5], [0, 1, 2, 4], [0, 1, 2, 4],
]
enum Pulse { RIFLE, CANNON, RICOCHET, SHIELD, BLOCK, CAST }
enum Impact { STEEL, CUT, LEAVES, SMOKE, BITE, CONTACT, BAYONET_TIP, HEAVY }

## 同一团火的烟柱与尘浪使用独立画稿，延迟层从各自的第零格开始。
static func burst_cell(id: StringName, spec: PixelFxShape, tick: int) -> Vector2:
	var row: Burst
	if spec.mode == 2:
		row = Burst.WAKE if spec.delay > 0.0 else Burst.DUST
	elif id == &"originium_burst":
		row = Burst.CRYSTAL
	elif id == &"explosion_small":
		row = Burst.SMALL
	else:
		row = Burst.SOOT if spec.delay > 0.0 else Burst.LARGE
	var starts: Array = CEL_STARTS[row]
	var column: int = starts.bsearch(tick, false) - 1
	return Vector2(maxi(0, column), row)

## 锚点按格内比例定义。所有镜像绕出手点进行，退出时还原画布。
static func cel(canvas: CanvasItem, sheet: Texture2D, cell: Vector2, column: int, row: int,
		at: Vector2, size: Vector2, angle: float = 0.0, pivot: Vector2 = Vector2(0.5, 0.5),
		tint: Color = Color.WHITE, mirror: bool = false) -> void:
	canvas.draw_set_transform(at, angle, Vector2(1, -1 if mirror else 1))
	canvas.draw_texture_rect_region(sheet, Rect2(-pivot * size, size),
		Rect2(Vector2(column, row) * cell, cell), tint)
	canvas.draw_set_transform(Vector2.ZERO)

## 各帧已画好尖端和内刃，横轴坐标64为判定外缘。
static func blade(canvas: CanvasItem, style: Blade, phase: int, radius: float, angle: float,
		at: Vector2 = Vector2.ZERO, tint: Color = Color.WHITE, reverse: bool = false) -> void:
	cel(canvas, BLADES, Vector2(64, 128), phase, style, at, Vector2(radius, radius * 2.0),
		angle, Vector2(0, 0.5), tint, reverse)

## 依据挥扫角宽选择相邻姿势，角色的原有时钟控制朝向和擦除。
static func blade_pose(span: float) -> int:
	if span < 0.55:
		return 0
	if span < 0.89:
		return 1
	if span < 1.22:
		return 2
	if span < 1.56:
		return 3
	if span < 1.77:
		return 4
	return 5 if span < 1.98 else 6

## 突刺的前端和尾部分别由真实扫掠的长度与后移量确定。
static func thrust(canvas: CanvasItem, style: Thrust, phase: int, at: Vector2, size: Vector2,
		angle: float, alpha: float, mirror: bool = false) -> void:
	cel(canvas, THRUSTS, Vector2(96, 32), phase, style, at, size, angle,
		Vector2(0, 0.5), Color(Color.WHITE, alpha), mirror)

## 烟、治疗与创痕分别锚在落地点和命中点。
static func impact(canvas: CanvasItem, style: Impact, phase: int, at: Vector2, size: Vector2,
		angle: float = 0.0, tint: Color = Color.WHITE) -> void:
	cel(canvas, IMPACTS, Vector2(48, 48), phase, style, at, size, angle, Vector2(0.5, 0.5), tint)

## 炮火、枪焰、金属迸溅的起点贴着枪口或甲面，护盾的中线落在接触点。
static func pulse(canvas: CanvasItem, style: Pulse, phase: int, at: Vector2, size: Vector2,
		angle: float, tint: Color = Color.WHITE) -> void:
	var pivot: Vector2 = Vector2(0.5, 0.5) if style in [Pulse.SHIELD, Pulse.BLOCK] else Vector2(0.12, 0.5)
	cel(canvas, PULSES, Vector2(48, 48), phase, style, at, size, angle, pivot, tint)
