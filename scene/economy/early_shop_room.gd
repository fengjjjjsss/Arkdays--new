## ===== 前三层安全商店：共用商人和交易界面，出口归所属章节 =====
extends "res://scene/world/mainline_level.gd"
@export var room_id: String = "" ## 商店的稳定身份。
@export var room_title: String = "" ## 共用HUD标题。
@export var encounter: Resource = Chapter4EncounterConfig.new() ## 兼容已烘焙的商店场景。
@export var boss_encounter: bool = false ## 商店不启动战斗。
@export var map_size: Vector2i = Vector2i(20, 14) ## 原有瓦片边界。
var reward_room: bool = true ## 安全商店允许单人离开。

## 无战斗房使用安全音乐；交易与出口由EarlyFloorFlow安装。
func _ready() -> void:
	AudioManager.play_campaign_bgm(self, "alt")
