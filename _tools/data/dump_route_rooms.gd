## ===== 路线网络生成的房间导出：可走格、出生门与检查点写成 JSON，供 build_route_networks.py 离线生成折线 =====
## Run with Godot --headless --path . --script res://_tools/data/dump_route_rooms.gd -- <输出.json> <房间场景>...
extends SceneTree

## 单例就绪后运行。
func _initialize() -> void:
	_run.call_deferred()

## 逐房实例化读取公共导航网格（含高台占格），只读不改场景。
func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var out: Dictionary = {}
	for index: int in range(1, args.size()):
		var path: String = args[index]
		var room: Node2D = (load(path) as PackedScene).instantiate() as Node2D
		root.add_child(room)
		var routes: RefCounted = load("res://scene/world/ground_route_grid.gd").for_room(room)
		var grid: AStarGrid2D = routes.get("grid") as AStarGrid2D
		var rows: Array = []
		for y: int in range(grid.region.position.y, grid.region.end.y):
			var row: String = ""
			for x: int in range(grid.region.position.x, grid.region.end.x):
				row += "#" if grid.is_point_solid(Vector2i(x, y)) else "."
			rows.append(row)
		var doors: Array = []
		for node: Node in room.find_children("*", "", true, false):
			if node.get("gate_id") != null and node is Node2D:
				var door: Node2D = node as Node2D
				var spawn: Vector2 = door.global_position + (door.get("spawn_offset") as Vector2)
				doors.append({"id": door.get("gate_id"), "blue": door.get("initial_blue"), "x": door.global_position.x, "y": door.global_position.y, "sx": spawn.x, "sy": spawn.y})
		var checkpoints: Array = []
		var markers: Node = room.get_node_or_null("Checkpoints")
		if markers != null:
			for marker: Node in markers.get_children():
				if marker is Node2D:
					checkpoints.append({"name": str(marker.name), "x": (marker as Node2D).global_position.x, "y": (marker as Node2D).global_position.y})
		out[path] = {"rows": rows, "doors": doors, "checkpoints": checkpoints}
		room.free()
	var file: FileAccess = FileAccess.open(args[0], FileAccess.WRITE)
	file.store_string(JSON.stringify(out))
	file.close()
	print("ROUTE_ROOMS_DUMPED ", out.size())
	quit()
