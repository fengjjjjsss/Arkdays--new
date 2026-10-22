extends Resource
class_name WaveConfig

## =============================================================================
## WaveConfig - Wave config resource
## =============================================================================
## Defines a single wave: name, delay, clear-requirement, spawn group list.
##
## Multiple spawn points run in parallel within a wave - each SpawnGroup
## has its own independent timer at its own Marker2D position.
## =============================================================================

@export var wave_name: String = ""
@export var delay_before_start: float = 0.0 ## 仅首波使用；后续大波次由WaveSpawner统一等待1秒。
@export var wait_until_cleared: bool = true
@export var spawn_groups: Array[SpawnGroup] = []
