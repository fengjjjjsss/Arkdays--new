extends Resource
class_name LevelConfig

## =============================================================================
## LevelConfig - Level config resource
## =============================================================================
## Defines a complete level: name + ordered wave list.
##
## Data hierarchy: LevelConfig -> WaveConfig[] -> SpawnGroup[] -> SpawnEntry[]
## Usage: drag level_X.tres into WaveSpawner's Level Config field.
## =============================================================================

@export var level_name: String = ""
@export var waves: Array[WaveConfig] = []
