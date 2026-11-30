extends SceneTree
## 查地图上到底有多少 Object 实例。
## 用法：godot --headless --path . --script tools/check_objects.gd
##
## 会打印两件事：
##   1. 分布图里有多少格被画过（数据层）
##   2. 运行时真正生成了多少个实例（渲染层）
## 两个数对不上说明配置有问题。

const SCENE := "res://scenes/levels/沙漠.tscn"

func _init():
	_run()
func _run():
	var a: Node = load(SCENE).instantiate()
	root.add_child(a)
	for i in range(60): await process_frame

	var tb = a.get_node("TerraBrush")
	var objs = tb.get("objects")
	print("=== TerraBrush.objects：%d 条配置 ===" % (objs.size() if objs else 0))

	# 数据层：直接读分布图
	var tz = tb.get("terrainZones")
	var zs = tz.get("zones") if tz else null
	for i in (objs.size() if objs else 0):
		var sc = objs[i].get("definition").get("objectScenes")
		var n_model: int = (sc as Array).size() if sc else 0
		var painted := -1
		if zs and zs.size() > 0:
			var imgs = zs[0].get("objectsImage")
			if imgs and i < imgs.size() and imgs[i] != null:
				var img: Image = imgs[i]
				painted = 0
				for y in img.get_height():
					for x in img.get_width():
						if img.get_pixel(x, y).r > 0.5:
							painted += 1
		print("  [%d] 模型 %d 个   图上画了 %s 格" % [
			i, n_model, "%d" % painted if painted >= 0 else "?（没有图）"])

	# 渲染层：数运行时的实例
	print("=== 运行时实例 ===")
	for c in tb.get_children():
		if c.get_class() == "Node3D" and c.get_child_count() > 0:
			var holder = c.get_child(0)
			for i in range(holder.get_child_count()):
				var cnt: int = holder.get_child(i).get_child_count()
				print("  槽 %d：%d 个实例%s" % [i, cnt, "  ← 有内容" if cnt > 0 else "  ← 空"])
	quit()
