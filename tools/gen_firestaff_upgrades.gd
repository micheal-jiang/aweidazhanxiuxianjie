extends SceneTree
## 给火球杖生成 4 条词条（对标 Megabonk Firestaff）
func _init():
	var p := "res://config/weapons/firestaff.tres"
	var d: WeaponDef = load(p)
	if d == null:
		push_error("加载失败"); quit(); return

	# 底值 10 伤害 / 2.0 爆炸 / 16 弹速 / 1 弹体
	var defs := [
		# id,    标题, 说明,                     字段,               op,   值,   上限
		# 值 = Megabonk 原值 ÷ 2。因为掷骰倍数 1~4，倍数 1 时正好是原值的一半，
		# 倍数 4 时是原值的两倍。
		["fire_ju", "聚", "多射出一颗火球。每颗都单独爆炸结算。", "projectile_count", "add", 0.5, 3],
		["fire_liao", "燎", "爆炸半径扩大，清屏能力直线上升。",     "blast_radius", "mul", 0.08, 4],
		["fire_ran", "燃", "火球直击伤害提高。",                   "damage",       "add", 1.25, 6],
		["fire_xun", "迅", "火球飞得更快，提前量更好算。",          "speed",        "mul", 0.10, 3],
	]
	var arr: Array[WeaponUpgrade] = []
	for row in defs:
		var u := WeaponUpgrade.new()
		u.id = StringName(row[0])
		u.title = String(row[1])
		u.desc = String(row[2])
		u.field = String(row[3])
		u.op = String(row[4])
		u.value = float(row[5])
		u.max_level = int(row[6])
		arr.append(u)
	d.upgrades = arr
	d.max_level = 8
	var err := ResourceSaver.save(d, p)
	print("火球杖词条 %d 条，保存 %s" % [arr.size(), "成功" if err == OK else "失败 %d" % err])
	for u in arr:
		print("  %s（%s）%s 每级 %s，上限 %d 级" % [u.title, u.id, u.field, u.op, u.max_level])
	quit()
