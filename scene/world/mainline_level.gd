extends Node2D

## ===== 在角色与波次_ready之前安装正式队伍，避免战前抢跑 =====
func _enter_tree() -> void:
	var manager: Node = load("res://scene/squad/mainline_squad.gd").new()
	manager.name = "MainlineSquad"
	manager.call("prepare_room", self)
	if bool(manager.get("active")):
		add_child(manager)
	else:
		manager.free()
