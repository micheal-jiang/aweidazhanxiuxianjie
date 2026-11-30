extends SceneTree
func _init():
	var paths := {
		"猪精001": "res://模型资源/猪精/猪精001.glb",
		"大象精": "res://模型资源/狮驼岭/大象精.glb",
		"牛精": "res://模型资源/狮驼岭/牛精.glb",
		"狮子精": "res://模型资源/狮驼岭/狮子精.glb",
		"大鹏精": "res://模型资源/狮驼岭/大鹏精.glb",
		"骆驼精": "res://模型资源/狮驼岭/骆驼精.glb",
		"小妖01": "res://模型资源/狮驼岭/小妖01.glb",
	}
	var ref := []
	for k in paths:
		var inst: Node3D = load(paths[k]).instantiate()
		root.add_child(inst)
		var sk: Skeleton3D = null
		var path_to_sk := ""
		for c in inst.find_children("*", "Skeleton3D", true, false):
			sk = c as Skeleton3D
			path_to_sk = String(inst.get_path_to(sk))
			break
		if sk == null:
			print("%-10s ✗ 没有 Skeleton3D" % k)
		else:
			var names := []
			for i in sk.get_bone_count(): names.append(sk.get_bone_name(i))
			names.sort()
			if ref.is_empty(): ref = names
			var same: bool = names == ref
			print("%-10s 骨骼 %3d 根  路径=%s  %s" % [k, names.size(), path_to_sk,
				"✓ 与猪精一致" if same else "✗ 不一致"])
		inst.queue_free()
	quit()
