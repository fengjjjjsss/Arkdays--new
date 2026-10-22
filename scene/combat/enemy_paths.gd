## =============================================================================
## enemy_paths.gd — 敌人资源路径的唯一出口（resources/enemies/<阵营>/）
## =============================================================================
## 为什么需要它：敌人资源按阵营分目录之后，路径不再是
## "res://scene/<名字>.tscn" 这一条规则——裸名（enemy_basic）在 common/，
## 而 enemy_reunion_* / enemy_sarkaz_* / enemy_drone_* 各在自己的阵营目录里。
## 这套映射如果写在代码里，就会被复制到十几处（测试、实验台、调参工具），
## 搬一次目录要改十几处，漏一处就是**静默加载失败**（房间没有敌人、
## 测试直接崩掉）。所以只留这一个出口。
##
## 名字前缀决定阵营——这正是分目录的依据，两者必须始终一致。
## =============================================================================
extends RefCounted
class_name EnemyPaths


## enemy_basic -> common ; enemy_reunion_hound -> reunion ; ...
static func faction(key: String) -> String:
	if key.begins_with("enemy_reunion_") or key.begins_with("enemy_floor2_"):
		return "reunion"
	if key.begins_with("enemy_sarkaz_") or key == "enemy_skullshatterer":
		return "sarkaz"
	if key.begins_with("enemy_drone_"):
		return "drone"
	return "common"


## 场景名（不含 .tscn）-> res:// 路径
static func scene_path(key: String) -> String:
	return "res://resources/enemies/%s/%s.tscn" % [faction(key), key]


## 配置资源名（不含 .tres）-> res:// 路径
static func config_path(key: String) -> String:
	return "res://resources/enemies/%s/%s.tres" % [faction(key), key]
