## ===== 第四章HUD：沿用既有波次、暂停、失败与队伍面板 =====
extends "res://scene/ui/ui.gd"

## 共用UI就绪后订阅波次状态，房间稍后配置时再刷新一次。
func _ready() -> void:
	super._ready()
	var battle: Chapter4Battle = get_parent().get_node("WaveSpawner") as Chapter4Battle
	battle.objective_changed.connect(_refresh_objective)
	_refresh_objective.call_deferred()

## 房间数据提供标题，避免依赖共享场景名解析地图身份。
func _show_level_intro() -> void:
	super._show_level_intro()

## 每次新波沿用前几章淡入后减弱的波次提示。
func _set_wave_label(_index: int) -> void:
	_refresh_objective()
	_wave_label.modulate.a = 0.0
	var tween: Tween = create_tween()
	tween.tween_property(_wave_label, "modulate:a", 1.0, 0.3)
	tween.tween_property(_wave_label, "modulate:a", 0.6, 2.0)

## 门控与Boss信息各自留在世界门标记和底部血条，左上角只显示Wave。
func _refresh_objective() -> void:
	if _wave_label == null:
		return
	var battle: Chapter4Battle = get_parent().get_node_or_null("WaveSpawner") as Chapter4Battle
	if battle == null:
		return
	var total: int = battle.room_waves.size()
	var encounter: Chapter4EncounterConfig = get_parent().get("encounter") as Chapter4EncounterConfig
	if total == 0 and encounter != null:
		total = encounter.waves.size()
	if bool(get_parent().get("boss_encounter")) and str(get_parent().get("room_id")) == "hidden":
		total = 1
	_wave_label.visible = total > 0
	var current: int = clampi(battle._current_wave_index + 1, 1, maxi(total, 1))
	_wave_label.text = "Wave %d / %d" % [current, total]
