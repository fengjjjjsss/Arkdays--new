## ===== 第五层超大地图地面：两段文本子场景，入树时把尾段瓦片并回本层 =====
## 单个 .tscn 文本要求 < 60 KB；高难图地面格数过多时，烘焙器按行拆成本层（上段）与子节点 GroundTail（下段，
## 独立的 _ground_tail.tscn）。入树时（任何兄弟节点 _ready 之前）把尾段逐格并回本层，寻路、材质过渡、
## 碰撞与所有按名查找 GroundTileMapLayer 的逻辑照常只看这一层。非 @tool：编辑器里两段各自显示、可分别手改。
extends TileMapLayer

## 入树即合并尾段；尾段随后停用并释放，重复入树也只是幂等覆盖。
func _enter_tree() -> void:
	for child: Node in get_children():
		var tail: TileMapLayer = child as TileMapLayer
		if tail == null or not str(tail.name).begins_with("GroundTail"):
			continue
		for cell: Vector2i in tail.get_used_cells():
			set_cell(cell, tail.get_cell_source_id(cell), tail.get_cell_atlas_coords(cell), tail.get_cell_alternative_tile(cell))
		tail.enabled = false
		tail.queue_free()
