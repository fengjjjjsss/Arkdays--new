## ===== 第五层工具战场根节点（测试夹具）：只提供战场读取的房间属性 =====
extends Node2D

var encounter: Resource = null ## Chapter5EncounterConfig。
var room_id: String = "c5_tool" ## 固定夹具身份。
var reward_room: bool = false ## 真实战斗房。
var descriptor: Dictionary = {} ## 战场 configure 不读注册表。
