## ===== 前三层事件房：沿用所属层路线，不生成第四层出口与搜刮 =====
extends "res://scene/world/mainline_level.gd"

@export var room_id: String = "" ## 共享事件种类身份，例如event_exchange。
@export var event_floor: int = 1 ## 所属层决定角色、收益与地图风格。
@export var room_title: String = "" ## 保留注册标题，出口仍只显示未知区域。
@export var encounter: Resource = null ## 空遭遇，仅用于编辑器与资源完整性检查。
@export var map_size: Vector2i = Vector2i(18, 12) ## 固定地面边界。
var boss_encounter: bool = false ## 共用Chapter4UI读取安全房标记。
var reward_room: bool = true ## 不启动普通波次，也不触发战斗入房补盾。
var loot_key: String = "" ## EarlyFloorFlow在安装事件控制器前赋值。
var room_cleared: bool = false ## 事件控制器显式结束后才放行。
var event_controller: Node = null ## 世界实体交互由共享控制器拥有。

## 安全房音乐；UI的延迟接线负责在队伍初始化前配置本层出口。
func _ready() -> void:
	AudioManager.play_campaign_bgm(self, "alt")

## 事件战斗由独立控制器负责，原房间波次不参与。
func start_event_combat() -> void:
	room_cleared = false
	var flow: Node = get_node_or_null("EarlyFloorFlow")
	if flow != null:
		flow.set("completed", false)
		for gate: Node in flow.get("gates"):
			gate.call("deactivate")

## 唯一事件完成入口，保留本层选路且不创建普通清房奖励。
func _on_room_completed(_reason: String = "event") -> void:
	if room_cleared:
		return
	room_cleared = true
	var flow: Node = get_node_or_null("EarlyFloorFlow")
	if flow != null:
		flow.call("complete_event")