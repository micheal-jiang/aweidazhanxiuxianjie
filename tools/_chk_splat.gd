extends SceneTree
func _init():
	var p := "res://terrainBrush相关_天宫/Splatmap_0_0_0.res"
	var img: Image = load(p)
	print("%s  %dx%d  format=%d" % [p.get_file(), img.get_width(), img.get_height(), img.get_format()])
	# 统计全 0 的像素（= 没有任何材质）
	var zero := 0
	var total := 0
	var samples: Array = []
	for y in range(0, 256, 4):
		for x in range(0, 256, 4):
			var c := img.get_pixel(x, y)
			total += 1
			if c.r + c.g + c.b + c.a < 0.01:
				zero += 1
				if samples.size() < 4: samples.append("(%d,%d)" % [x, y])
	print("全透明（无材质）像素 %d / %d  = %.1f%%" % [zero, total, 100.0 * zero / total])
	print("样例：%s" % str(samples))
	# 看一张正常像素的值
	print("中心像素 = %s" % str(img.get_pixel(128, 128)))
	print("左上像素 = %s" % str(img.get_pixel(10, 10)))
	quit()
