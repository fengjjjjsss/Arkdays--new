## ===== AI 计数钩子（只读诊断；默认关闭）=====
## 只在探针显式 `enable(true)` 时累加；关闭时每次调用只是一次静态布尔判断，不参与任何决策。
## 静态状态放在字典里，便于外部通过 `state()` / `enable()` / `reset()` 读取与清零。
static var _state: Dictionary = {
	"enabled": false,
	"ray": 0,
	"astar": 0,
	"astar_usec": 0,
}

## 开关计数。
static func enable(on: bool) -> void:
	_state["enabled"] = on

## 清零本帧/本段的计数。
static func reset() -> void:
	_state["ray"] = 0
	_state["astar"] = 0
	_state["astar_usec"] = 0

## 读计数快照。
static func state() -> Dictionary:
	return _state.duplicate()

static func add_ray() -> void:
	if bool(_state["enabled"]):
		_state["ray"] = int(_state["ray"]) + 1

static func add_astar(began_usec: int) -> void:
	if bool(_state["enabled"]):
		_state["astar"] = int(_state["astar"]) + 1
		_state["astar_usec"] = int(_state["astar_usec"]) + (Time.get_ticks_usec() - began_usec)
