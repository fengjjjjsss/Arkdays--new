## ===== 战斗模式技能测量靶 =====
extends Player
var hits: Array[float] = []
## 测试靶只有队员身份与生命。
func _ready() -> void:
	add_to_group(&"player")
	current_hp = 100.0
## 不接收输入。
func _physics_process(_delta: float) -> void:
	pass
## 保留真实受击种类接口。
func receive_attack(amount: float, _kind: StringName, _source: Node = null) -> void:
	hits.append(amount)
## 击退不改变下一招测量原点。
func receive_forced_displacement(_offset: Vector2, _duration: float, _knockback: bool = true) -> void:
	pass
