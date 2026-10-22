extends Resource
class_name SpawnGroup

## =============================================================================
## SpawnGroup - Single spawn point configuration
## =============================================================================
## Full config for one Marker2D spawn point: enemy queue + patrol route.
##
## Patrol logic:
##   - Enemy follows checkpoint list to the end
##   - patrol_loops > 0: loop N more times, then chase player
##   - patrol_loops = 0: chase player after one pass
##   - chase_after_patrol: true = chase player after patrol (default)
##                         false = hold at the final checkpoint
## =============================================================================

@export var spawn_point_name: String = ""
@export var spawn_entries: Array[SpawnEntry] = []
## 本出生点小队的**开始等待**（秒）：>0 时这一队比同波其它出生点晚开始出人，用来错开小队、
## 降低同时存在的敌人数。默认 0 = 与旧行为逐帧一致（同波各队同时开始）。
@export var start_delay: float = 0.0
@export var patrol_points: Array[String] = []
@export var patrol_loops: int = 0
@export var chase_after_patrol: bool = true
