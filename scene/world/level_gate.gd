## =============================================================================
## level_gate.gd - 通关传送门（Area2D）+ 出口荧光弱引导
## =============================================================================
## 波次全部清空后激活（连接 WaveSpawner.all_waves_cleared），在原本的出怪点
## 显示出口，玩家走进触发区域即保存状态并切换到下一张图。
##
## 【弱引导 = 荧光闪烁】不再用"大箭头指着"，也没有指路条纹：
##   一个约 40px 宽的荧光光斑，呼吸 + 偶发强闪（像坏掉的荧光灯管），
##   中心留空所以不会把站在出口上的玩家糊住。
##   光晕由 exit_beacon.gdshader 程序化生成（阶梯量化，像素风不糊）；
##   闪烁节奏用 _process 里的解析式驱动 —— 零 Tween，从设计上消除
##   "循环 Tween 目标被释放 → release 包死循环"那类坑。
##
## 【解耦】本节点只发 gate_activated 信号；ui.gd 不认识它，它也不改任何 UI 节点。
##
## 【已知坑】出口原本 z=0 且节点序在 GroundTileMapLayer 之前，被地面瓦片完全盖住，
## 玩家根本看不到出口。这里显式抬到 EXIT_Z_INDEX。
## =============================================================================
extends Area2D

## 出口特效的绘制层级（地面/覆盖层为 0，力场 1，爆炸特效 5/6，HUD 是 CanvasLayer）
const EXIT_Z_INDEX: int = 4
## 荧光光斑半径（px）：玩家视觉半宽约 10px，20px 半径足够显眼又不糊住人
const BEACON_RADIUS: float = 20.0
## 呼吸周期（秒）：取 3600 的整数分之一，避免 TIME 回绕时相位跳变
const BREATH_PERIOD: float = 1.6
## 呼吸的透明度下限 / 上限
const BREATH_MIN: float = 0.30
const BREATH_MAX: float = 0.62
## 荧光灯管式强闪的周期（秒）与时间片：亮 70ms / 灭 50ms / 再亮 60ms
const FLICKER_CYCLE: float = 2.4
const FLICKER_ON_A: float = 0.07
const FLICKER_OFF: float = 0.05
const FLICKER_ON_B: float = 0.06
## 荧光核（中心亮斑）尺寸与颜色
const CORE_HALF: float = 4.0
const CORE_COLOR: Color = Color(0.94, 1.0, 0.98, 0.95)
## 信标着色器（必须 preload：导出包按编译期依赖收集资源）
const BEACON_SHADER: Shader = preload("res://scene/effects/shaders/exit_beacon.gdshader")
## 信标着色器参数名
const BEACON_RADIUS_PARAMETER: StringName = &"beacon_radius"
const BEACON_RINGS_PARAMETER: StringName = &"ring_count"
const BEACON_HOLLOW_PARAMETER: StringName = &"hollow_radius"
const BEACON_STRENGTH_PARAMETER: StringName = &"beacon_strength"

## 出口激活时发出（弱引导订阅此信号，不反向依赖本节点）
signal gate_activated()

## 下一关场景文件路径（res:// 形式），为空则不切换（本图为终点，仅提示）
@export var next_level_path: String = ""

## 传送门是否已激活（激活后玩家进入才会触发切换）
@export var gate_active: bool = false

## 触发半径（CircleShape2D 的 radius）
@export var gate_radius: float = 36.0

## 玩家所在物理层（Player 层 = 2），Area2D 据此检测玩家走进
@export var player_collision_layer: int = 2

## 荧光光斑（着色器四边形，唯一的引导视觉）
@onready var _beacon: Polygon2D = _build_beacon()

## 荧光核（中心亮斑，跟着闪烁一起呼吸）
@onready var _core: Polygon2D = _build_core()

## 内部碰撞形状节点引用（_ready 中程序化创建）
@onready var _collision_shape: CollisionShape2D = _build_collision_shape()

## 闪烁相位累计（秒）
var _anim_time: float = 0.0


## _ready：建立碰撞与荧光，连接 WaveSpawner 信号与 body_entered
func _ready() -> void:
	add_to_group(&"level_gate")
	# 关键修复：出口必须画在地面/覆盖瓦片之上，否则完全看不见
	z_index = EXIT_Z_INDEX
	add_child(_beacon)
	add_child(_core)
	# 【关键】形状节点必须真的入树，否则 Area2D 没有任何碰撞形状、body_entered 永不触发。
	# 上一版改写成"去掉大箭头"时漏掉了这一行，导致全游戏所有出口都点不亮也走不进去
	# （奖励房出不去、打完庞贝也没有下一关）。
	add_child(_collision_shape)

	monitoring = true  # Area2D 检测开关

	# 关键：触发需要双向匹配 —— 玩家 body 的 mask(World 层=1) 要能匹配本 Area 的 layer，
	# 且本 Area 的 mask 要匹配玩家 body 的 layer(Player 层=2)。
	collision_layer = 1
	collision_mask = player_collision_layer

	# 默认禁用碰撞与视觉（未激活时不可见）
	_collision_shape.set_deferred("disabled", true)
	_beacon.visible = false
	_core.visible = false

	body_entered.connect(_on_body_entered)

	# 尝试连接当前场景 WaveSpawner 的 all_waves_cleared 信号
	var scene_root: Node = get_parent()
	var spawner: Node = null
	if scene_root != null:
		spawner = scene_root.get_node_or_null("WaveSpawner")
	if spawner != null and spawner.has_signal("all_waves_cleared"):
		spawner.all_waves_cleared.connect(_on_all_waves_cleared)
		print("[LevelGate] 已连接 WaveSpawner.all_waves_cleared")
	elif scene_root == null or scene_root.get("reward_room") != true:
		push_warning("[LevelGate] 未找到 WaveSpawner 或其 all_waves_cleared 信号，传送门将无法自动激活")


## 构建圆形碰撞形状节点（返回未加父的实例）
func _build_collision_shape() -> CollisionShape2D:
	var shape: CollisionShape2D = CollisionShape2D.new()
	var circle: CircleShape2D = CircleShape2D.new()
	circle.radius = gate_radius
	shape.shape = circle
	shape.disabled = true
	return shape


## 构建荧光光斑：一个正方形贴片，光晕与扩散环全部由着色器按 UV 程序化生成
func _build_beacon() -> Polygon2D:
	var half: float = BEACON_RADIUS
	var poly: Polygon2D = Polygon2D.new()
	poly.polygon = PackedVector2Array([
		Vector2(-half, -half), Vector2(half, -half), Vector2(half, half), Vector2(-half, half),
	])
	# 显式给 UV：着色器按 UV 中心算光晕，不能依赖 Polygon2D 的自动 UV
	poly.uv = PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0),
	])
	poly.color = Color.WHITE
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = BEACON_SHADER
	if material.shader != null:
		material.set_shader_parameter(BEACON_RADIUS_PARAMETER, BEACON_RADIUS)
		# 只要一圈扩散环：荧光比"信号塔"更安静
		material.set_shader_parameter(BEACON_RINGS_PARAMETER, 1.0)
		material.set_shader_parameter(BEACON_HOLLOW_PARAMETER, 8.0)
		material.set_shader_parameter(BEACON_STRENGTH_PARAMETER, 0.85)
	poly.material = material
	poly.visible = false
	return poly


## 构建荧光核：中心的小亮斑（无着色器，靠 modulate 跟着闪烁走）
func _build_core() -> Polygon2D:
	var poly: Polygon2D = Polygon2D.new()
	poly.polygon = PackedVector2Array([
		Vector2(-CORE_HALF, -CORE_HALF), Vector2(CORE_HALF, -CORE_HALF),
		Vector2(CORE_HALF, CORE_HALF), Vector2(-CORE_HALF, CORE_HALF),
	])
	poly.color = CORE_COLOR
	poly.visible = false
	return poly


## 激活：延迟启用碰撞以兼容物理回调，点亮荧光并只广播一次。
func activate() -> void:
	_refresh_boss_title()
	var was_active: bool = gate_active
	gate_active = true
	_collision_shape.set_deferred("disabled", false)
	_beacon.visible = true
	_core.visible = true
	_anim_time = 0.0
	print("[LevelGate] 出口已开启！next_level_path=%s" % next_level_path)
	if not was_active:
		gate_activated.emit()


## 停用：即时关闭逻辑入口，延迟禁用碰撞以避开物理查询刷新。
func deactivate() -> void:
	var title: CanvasItem = get_node_or_null("RouteTitle") as CanvasItem
	if title != null:
		title.hide()
	gate_active = false
	_collision_shape.set_deferred("disabled", true)
	_beacon.visible = false
	_core.visible = false


## WaveSpawner.all_waves_cleared 回调：清波后若配置了下一关则激活
func _on_all_waves_cleared() -> void:
	if get_parent().get_node_or_null("MainlineSquad") != null:
		return
	if next_level_path != "":
		print("[LevelGate] 全部波次清空，出口已开启")
		activate()
	else:
		print("[LevelGate] 全部波次清空（本图为终点，无下一张图）")


## body_entered 回调：玩家走进触发区即保存状态并切换场景
func _on_body_entered(body: Node) -> void:
	_try_transition.call_deferred(body)


## 双保险：玩家站在传送门旁按 ENTER 也能触发切换（Area2D 之外的手动入口）
func _unhandled_input(event: InputEvent) -> void:
	if not gate_active:
		return
	if not event.is_action_pressed("ui_accept"):
		return
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	var player: Node2D = tree.get_first_node_in_group("player") as Node2D
	var squad: Node = get_parent().get_node_or_null("MainlineSquad")
	if squad != null and not (squad.get("members") as Array).is_empty():
		player = squad.get("members")[int(squad.get("controlled_index"))] as Node2D
	if player != null and global_position.distance_to(player.global_position) < gate_radius + 20.0:
		_try_transition(player)
		# 标记输入已处理要用 Viewport，SceneTree 上没有这个方法
		var viewport: Viewport = get_viewport()
		if viewport != null:
			viewport.set_input_as_handled()


## 统一切换逻辑：判组 → 保存玩家状态 → 切换场景
## 【顺序】解除武装必须放在"切换场景"调用成功之后：中间任何一步出错都不会让出口永久失效。
func _try_transition(body: Node) -> void:
	var flow: Node = get_parent().get_node_or_null("EarlyFloorFlow")
	if flow != null and bool(flow.call("handles_exit")):
		flow.call("take_exit", self, body)
		return
	if not gate_active:
		return
	if body == null or not body.is_in_group("player"):
		return

	var squad: Node = get_parent().get_node_or_null("MainlineSquad")
	if squad != null:
		if not bool(squad.call("can_exit", body)):
			return
		squad.call("save_party")

	# 保存玩家状态到 GameState autoload（字段判空保护）
	var hp_val: float = 3.0
	var shield_val: float = 0.0
	if body.get("current_hp") != null:
		hp_val = float(body.get("current_hp"))
	if body.get("shield_cells") != null:
		shield_val = float(body.get("shield_cells"))

	var gs: Node = get_node_or_null("/root/GameState")
	if squad == null and gs != null and gs.has_method("save_player_state"):
		var equipment: Dictionary = body.call("capture_role_state") if body.has_method("capture_role_state") else {}
		gs.save_player_state(hp_val, shield_val, equipment)
		print("[LevelGate] 已保存玩家状态 hp=%.1f shield=%.1f" % [hp_val, shield_val])

	if next_level_path == "":
		return
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	var early_flow: Node = get_parent().get_node_or_null("EarlyFloorFlow")
	if early_flow != null:
		early_flow.set("transitioning", true)
		Chapter4Rewards.abandon(str(early_flow.get("loot_key")))
	print("[LevelGate] 切换场景 -> %s" % next_level_path)
	preload("res://scene/world/room_transition.gd").go(next_level_path)
	gate_active = false
	if gs != null:
		gs.set("current_level_index", int(gs.get("current_level_index")) + 1)


## _process：激活后驱动荧光闪烁（解析式，零 Tween）
func _process(delta: float) -> void:
	if not gate_active:
		return
	_anim_time += delta
	var alpha: float = _beacon_alpha()
	var breath: float = 0.5 + 0.5 * sin(_anim_time * TAU / BREATH_PERIOD)
	_beacon.modulate.a = alpha
	_beacon.scale = Vector2.ONE * (1.0 + 0.06 * breath)
	_core.modulate.a = alpha
	_core.scale = Vector2.ONE * (0.8 + 0.45 * breath)
	if has_overlapping_bodies():
		_retry_occupied_exit.call_deferred()


## 角色入门时可能仍被剧情/奖励锁拦下；解锁后无需先退出触发区再重进。
func _retry_occupied_exit() -> void:
	if not gate_active:
		return
	for body: Node2D in get_overlapping_bodies():
		if not body.is_in_group("player"):
			continue
		_try_transition(body)
		if not is_inside_tree() or not gate_active:
			return


## 荧光透明度：基底呼吸 + 每 2.4 秒一组"坏灯管"强闪
func _beacon_alpha() -> float:
	var breath: float = 0.5 + 0.5 * sin(_anim_time * TAU / BREATH_PERIOD)
	var alpha: float = lerpf(BREATH_MIN, BREATH_MAX, breath)
	var phase: float = fmod(_anim_time, FLICKER_CYCLE)
	if phase < FLICKER_ON_A:
		return 1.0
	if phase < FLICKER_ON_A + FLICKER_OFF:
		return 0.05
	if phase < FLICKER_ON_A + FLICKER_OFF + FLICKER_ON_B:
		return 1.0
	return alpha


## 每个出口开启时按目的地显示区域类别（战斗/危险/凶险/险路恶敌/安全的角落/未知）；
## 已有路线牌原位更新，避免双重文字。第四层路线门自己管理选项牌，这里只补Boss口径。
func _refresh_boss_title() -> void:
	var presentation: Script = preload("res://scene/world/room_presentation.gd")
	if has_method("set_option_title"):
		if presentation.is_boss_destination(next_level_path):
			call("set_option_title","险路恶敌")
		return
	var title: String = str(presentation.call("area_for_path", next_level_path))
	if title.is_empty():
		return
	var label: Label = get_node_or_null("RouteTitle") as Label
	if label == null:
		label = Label.new()
		label.name = "RouteTitle"
		label.position = Vector2(-48,22)
		label.size = Vector2(96,36)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_override("font",preload("res://resources/font/IPix.ttf"))
		label.add_theme_font_size_override("font_size",10)
		add_child(label)
	label.text = title
	label.show()
