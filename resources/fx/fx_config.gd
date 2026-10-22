extends Resource
class_name FxConfig

## =============================================================================
## FxConfig - 特效可调数值（一个类装多种特效的旋钮）
## =============================================================================
## 用法：每种特效一个 .tres（`resources/fx/<效果>.tres`）。特效脚本里挂
## `@export var config: FxConfig`：非空时以它为准，为空时回退到脚本内声明的
## 默认值 —— 所以「没挂配置」与重构前逐帧一致。
##
## 字段按用途分组，某个特效只读它自己那一组，其余留默认即可。这与
## `resources/pickups/pickup_config.gd` 是同一种风格（一个类覆盖多种类型），
## 而不是给每个特效各建一个小类。
##
## 改数值：在 Godot 里双击对应的 .tres 编辑，不需要碰任何 .gd 文件。
##
## 为什么不用给脚本加 `@export`：特效节点全部由代码 `SCRIPT.new()` 创建、
## 从不放进 .tscn，`@export` 只对「场景里的实例」有意义，对它们不增加任何
## 可调性。真正的可调性来自「数值住在资源里」。
## =============================================================================

## ---- 通用 ----
## 总时长（秒）
@export_range(0.01, 5.0, 0.01) var duration: float = 0.26

## ---- ShockwaveFx（震荡弹冲击波）→ resources/fx/shockwave.tres ----
## 弹出段 / 扩张段的分界（占总时长的比例）
@export_range(0.01, 0.9, 0.01) var pop_ratio: float = 0.15
## 环线宽（整数像素）
@export_range(1, 8, 1) var ring_width: int = 2
@export_range(1, 8, 1) var ring_width_pop: int = 3
## 辐条长度与宽度（整数像素）
@export_range(1, 32, 1) var spoke_length: int = 5
@export_range(1, 8, 1) var spoke_width: int = 2
## 配色（与危险橙 / 进度黄 / 出口青 / HUD 红心都不撞）
@export var ring_color: Color = Color(0.184, 0.831, 1.0, 1.0)        # #2FD4FF
@export var ring_highlight: Color = Color(0.874, 0.969, 1.0, 1.0)    # #DFF7FF
@export var core_color: Color = Color(0.874, 0.969, 1.0, 0.55)
