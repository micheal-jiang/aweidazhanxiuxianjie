extends SceneTree
## 给 desert_deco.tscn 里的单体装饰加碰撞体。
## 只处理顶点少的"单体"（山、崖、门、柱），不碰合并的 RockCluster/ScatteredStone。
const SCENE := "res://场景/沙漠/desert_deco.tscn"

## 节点名 -> 碰撞类型（"trimesh" 或 "convex"）
const JOBS := {
	"Mesa": "trimesh",
	"ForegroundCliff": "trimesh",
	"LeftDistantMesa": "trimesh",
	"RuinedGate": "trimesh",
	"Banner": "trimesh",
	"StonePillar": "convex",
}

func _init():
	var ps: PackedScene = load(SCENE)
	if ps == null:
		print("加载失败"); quit(); return
	var root: Node = ps.instantiate()
	root.owner = null
	var made := 0
	for name in JOBS:
		var mi := root.find_child(name, true, false) as MeshInstance3D
		if mi == null:
			print("  ! 找不到 %s" % name); continue
		if mi.mesh == null:
			print("  ! %s 没有 mesh" % name); continue
		var body := StaticBody3D.new()
		body.name = name + "_Col"
		var cs := CollisionShape3D.new()
		cs.name = "Shape"
		if JOBS[name] == "trimesh":
			cs.shape = mi.mesh.create_trimesh_shape()
		else:
			cs.shape = mi.mesh.create_convex_shape()
		if cs.shape == null:
			print("  ! %s 生成形状失败" % name)
			body.free(); cs.free(); continue
		# ⚠️ 顺序必须是：先进树 → 再设 owner。
		# 反过来 owner 链建立不起来，pack() 会漏掉 CollisionShape3D，
		# 存出来的 tscn 里只有空的 StaticBody3D。
		mi.add_child(body)
		body.owner = root
		body.add_child(cs)
		cs.owner = root
		# 碰撞体跟随 mesh 的变换
		body.transform = Transform3D.IDENTITY
		made += 1
		var faces := 0
		if JOBS[name] == "trimesh":
			var arr := mi.mesh.surface_get_arrays(0)
			faces = (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3 if arr[Mesh.ARRAY_INDEX] != null else 0
		print("  ✓ %-18s %s  (%d 面)" % [name, JOBS[name], faces])

	var out := PackedScene.new()
	var err := out.pack(root)
	if err != OK:
		print("打包失败: %d" % err); quit(); return
	err = ResourceSaver.save(out, SCENE)
	print("保存: %s  (加了 %d 个碰撞体)" % ["OK" if err == OK else "失败 %d" % err, made])
	quit()
