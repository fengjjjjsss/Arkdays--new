extends Resource
class_name SpawnEntry

## =============================================================================
## SpawnEntry - Single spawn instruction
## =============================================================================
## Defines one enemy type to spawn consecutively count times.
## Multiple SpawnEntries in a SpawnGroup execute in array order.
## =============================================================================

@export var enemy_scene: PackedScene
@export var count: int = 1
