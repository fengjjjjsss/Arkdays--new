## ===== 可改键动作的按下判定：兼容物理键码与逻辑键码 =====
## 设置页改键后，Q/F/E/空格等功能键都走 InputMap 动作；这里额外兼容只带逻辑 keycode
## 的合成事件（旧回归脚本与部分输入法），避免物理键定义的动作把它们漏掉。
extends RefCounted
class_name InputActions

## 事件是否为该动作的一次新按下（不含长按重复）。
static func pressed(event: InputEvent, action: StringName) -> bool:
	if event.is_action_pressed(action):
		return true
	if not event is InputEventKey or not InputMap.has_action(action):
		return false
	var key: InputEventKey = event as InputEventKey
	if not key.pressed or key.echo:
		return false
	return _bound_key(key, action)

## 事件是否为该动作的松开（长按类操作在松开时结算短按）。
static func released(event: InputEvent, action: StringName) -> bool:
	if event.is_action_released(action):
		return true
	if not event is InputEventKey or not InputMap.has_action(action):
		return false
	var key: InputEventKey = event as InputEventKey
	if key.pressed:
		return false
	return _bound_key(key, action)

## 按键是否命中动作绑定的物理键或逻辑键。
static func _bound_key(key: InputEventKey, action: StringName) -> bool:
	for bound: InputEvent in InputMap.action_get_events(action):
		if not bound is InputEventKey:
			continue
		var code: Key = (bound as InputEventKey).physical_keycode
		if code == KEY_NONE:
			code = (bound as InputEventKey).keycode
		if code != KEY_NONE and (key.keycode == code or key.physical_keycode == code):
			return true
	return false
