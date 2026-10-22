## ===== 裂伤标记：流血敌人身上的小伤口与滴落 =====
## 与燃烧（橙色火焰）区分：暗红斜向伤口 + 每秒落下的血滴，2px 像素栅格、硬边不抗锯齿。
## 作为敌人子节点跟随；流血结束、收割或敌人释放时由 Enemy.clear_bleed() 移除。
extends Node2D

const CELL: int = 2 ## 与弑君者刀光、追猎标记同一套 2px 像素栅格
const WOUND: Color = Color(0.62, 0.05, 0.1) ## 伤口暗红
const DROP: Color = Color(0.85, 0.12, 0.16) ## 血滴亮红
const DRIP_PERIOD: float = 1.0 ## 与流血每秒一跳同步的滴落周期

var _time: float = 0.0 ## 滴落动画时钟


## 压在敌人身体之上，避免被精英描边遮住。
func _ready() -> void:
	z_as_relative = false
	z_index = 9
	add_to_group(&"bleed_mark")


## 只驱动视觉；跳伤节拍由 Enemy._update_bleed 按战斗 delta 结算。
func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


## 斜向三格伤口 + 下落血滴（落到脚边淡出）。
func _draw() -> void:
	for index: int in range(3):
		draw_rect(Rect2(Vector2(-4 + index * CELL, -14 + index * CELL), Vector2(CELL, CELL)), WOUND)
	var phase: float = fmod(_time, DRIP_PERIOD) / DRIP_PERIOD
	var fall: float = floorf(phase * 8.0) * CELL
	draw_rect(Rect2(Vector2(0, -8 + fall), Vector2(CELL, CELL)), Color(DROP.r, DROP.g, DROP.b, 1.0 - phase * 0.7))
