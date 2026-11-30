extends SceneTree
func _init():
	var out := {}
	for pair in [["猪精", "res://模型资源/猪精/猪精001.glb"], ["牛精", "res://模型资源/狮驼岭/牛精.glb"]]:
		var inst: Node3D = load(pair[1]).instantiate()
		root.add_child(inst)
		for c in inst.find_children("*", "Skeleton3D", true, false):
			var sk: Skeleton3D = c
			var names := []
			for i in sk.get_bone_count(): names.append(sk.get_bone_name(i))
			out[pair[0]] = names
			break
		inst.queue_free()
	var a: Array = out["猪精"]
	var b: Array = out["牛精"]
	var common := []
	for n in a:
		if b.has(n): common.append(n)
	print("猪精 %d 根，牛精 %d 根，共有 %d 根" % [a.size(), b.size(), common.size()])
	print("猪精有但牛精没有：%s" % str(a.filter(func(x): return not b.has(x)).slice(0, 8)))
	print("牛精有但猪精没有：%s" % str(b.filter(func(x): return not a.has(x)).slice(0, 8)))
	print("共有前 10：%s" % str(common.slice(0, 10)))
	quit()
