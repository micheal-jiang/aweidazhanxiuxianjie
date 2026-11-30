extends "res://scripts/levels/arena.gd"
## 展示场景用：继承正常关卡的全部逻辑，但砍掉敌人和关卡流程，只留地形 + 角色。
##
## 头发布料的所有参数都在检查器的「头发布料」分组里，改完按 F5 生效。
## 这些值会在 _ready 里一次性写给 BoneClothSimulator3D，运行时不会热更新。

# ============ 头发布料参数（检查器里调） ============

@export_group("布料 · 基础")
## 预设。addons/bone_cloth/presets/ 下有 8 个，换一个能整体换风格。
@export var preset: Resource = preload("res://addons/bone_cloth/presets/hair_long.tres")
## 重力。0 = 头发漂浮，4~6 = 正常下垂，10+ = 往下坠。
## ⚠️ 预设里不含重力，这里不设就是 0。
@export_range(0.0, 20.0, 0.1) var gravity: float = 4.0
## 硬度。越小越软。0.004 很飘，0.02 偏挺，0.05 以上基本是硬条。
@export_range(0.0, 0.2, 0.001) var stiffness: float = 0.004
## 阻尼。越大越"重"、摆得越慢。0.05 轻快，0.2 粘滞。
@export_range(0.0, 1.0, 0.005) var drag: float = 0.05
## 最大摆角（弧度）。1.9 ≈ 109°。
@export_range(0.0, 3.14, 0.01) var limit_angle: float = 1.9
## 碰撞半径（米）。头发是薄壳，用 0.01~0.02；设 0.035 会把头发整体撑开。
@export_range(0.0, 0.1, 0.001) var radius: float = 0.012
## 惯性与深度惯性。角色加速/转身时头发甩出去的力度，0 = 不甩。
@export_range(0.0, 1.0, 0.01) var inertia: float = 0.6
@export_range(0.0, 1.0, 0.01) var depth_inertia: float = 0.6

@export_group("布料 · 根部")
## 根部硬度倍率。1.0 = 根部完全锁死（不穿头皮），0 = 和末端一样软。
@export_range(0.0, 1.0, 0.01) var root_stiffness: float = 1.0
## 根部摆角限制倍率。0 = 根部不许摆，1 = 全幅。
@export_range(0.0, 1.0, 0.01) var root_limit: float = 0.0
## 根部占整条链的比例。0.35 表示前 35% 的骨骼受上面的限制。
@export_range(0.05, 0.9, 0.01) var root_ratio: float = 0.35

@export_group("风")
@export var wind_enabled: bool = true
## 风力。0 = 无风，6 = 明显飘动。
@export_range(0.0, 20.0, 0.1) var wind_strength: float = 6.0
## 湍流。越大越乱。
@export_range(0.0, 5.0, 0.1) var wind_turbulence: float = 1.2
## 频率（Hz）。摆动的快慢。
@export_range(0.1, 5.0, 0.1) var wind_frequency: float = 1.4
## 风对模拟的影响系数。
@export_range(0.0, 1.0, 0.01) var wind_sync: float = 1.0

@export_group("碰撞")
@export var head_collision: bool = true
## 头部碰撞球半径（米）。实测头的最大半径 0.112，取 0.115 刚好包住。
@export_range(0.02, 0.3, 0.005) var head_collision_radius: float = 0.115
## 球心相对 head.x 骨骼的上移量（米）。
## ⚠️ head.x 骨骼在**脖子**高度（y=6.178），而头的实际中心在 y=6.28，
## 骨架比头心低 0.10 米 —— 不移上去，头顶就没有碰撞，头发会直接穿进后脑。
@export_range(0.0, 0.25, 0.005) var head_center_offset: float = 0.10
## 躯干碰撞（脖、胸、背、腰）。关掉头发会直接穿过身体。
@export var body_collision: bool = true
## 肩膀碰撞。头发搭在肩上那块会横穿，勾上补两个球（用插件的 mirror 一个节点管左右）。
@export var shoulder_collision: bool = true
## 肩膀球半径。实测肩线 y=6.13 处横截面半径 0.139（含手臂），取 0.10 只包肩头。
@export_range(0.03, 0.2, 0.005) var shoulder_collision_radius: float = 0.10
## 躯干碰撞整体缩放。头发穿进身体就调大，头发被顶得离身体太远就调小。
@export_range(0.5, 2.0, 0.01) var body_collision_scale: float = 0.88


# ============ 逻辑 ============

func _ready() -> void:
	await super._ready()

	# 关刷怪 + 清掉已经刷出来的（GameDirector 会在 _ready 里下发一次波次参数，
	# 光在 tscn 里设 total_cap=0 挡不住）
	$SpawnDirector.set_process(false)
	$EnemyManager.clear_all()
	# clear_all() 只清逻辑集合，不隐藏节点 —— 展示场景直接整棵关掉渲染
	$EnemyManager.visible = false

	await _setup_hair_cloth()


func _setup_hair_cloth() -> void:
	var model_root: Node = get_node_or_null("Player/ModelRoot")
	if model_root == null:
		push_warning("[展示] 找不到 Player/ModelRoot，跳过头发布料")
		return
	var sk: Skeleton3D = _find_skeleton(model_root)
	if sk == null:
		push_warning("[展示] 模型里没有 Skeleton3D")
		return

	var chains := _find_hair_chains(sk)
	print("[展示] 找到 %d 条头发链" % chains.size())
	if chains.is_empty():
		return

	var sim = ClassDB.instantiate("BoneClothSimulator3D")
	sim.name = "HairCloth"
	sk.add_child(sim)

	# ⚠️ 必须等一帧再配链。
	# 源码：set_root_bone_name() 里 `Skeleton3D *skeleton = get_skeleton();`
	# 拿不到骨架时**只把名字存下来，不解析成骨骼索引**，root_bone 保持 -1，
	# 然后 _build_joints() 里 `if (root < 0) return false;` 链的 joints 变空、
	# 被 _build_branches 静默跳过 —— 表现就是「配了但完全不动」。
	await get_tree().process_frame

	sim.set("active", true)
	sim.set("influence", 1.0)

	if preset != null:
		sim.call("apply_preset", preset)

	# 基础参数（覆盖预设）
	sim.set("gravity/value", gravity)
	sim.set("gravity/direction", Vector3(0.0, -1.0, 0.0))
	sim.set("stiffness/value", stiffness)
	sim.set("drag/value", drag)
	sim.set("limit_angle/value", limit_angle)
	sim.set("radius/value", radius)
	sim.set("radius/rest_overlap", true)
	sim.set("inertia", inertia)
	sim.set("depth_inertia", depth_inertia)
	# hair_long 预设有 link_spacing/value = 1.0，比整条链还长，会把关节合并成刚体
	sim.set("link_spacing/value", 0.0)

	# 根部锁死曲线：按「链上位置」插值，0 = 根，1 = 末节
	var stiff_curve := Curve.new()
	stiff_curve.add_point(Vector2(0.0, root_stiffness))
	stiff_curve.add_point(Vector2(root_ratio, 0.15))
	stiff_curve.add_point(Vector2(1.0, 0.0))
	sim.set("stiffness/damping_curve", stiff_curve)

	var angle_curve := Curve.new()
	angle_curve.add_point(Vector2(0.0, root_limit))
	angle_curve.add_point(Vector2(root_ratio + 0.05, 0.5))
	angle_curve.add_point(Vector2(1.0, 1.0))
	sim.set("limit_angle/damping_curve", angle_curve)

	sim.call("set_chain_count", chains.size())
	for i in chains.size():
		sim.call("set_root_bone_name", i, chains[i][0])
		sim.call("set_end_bone_name", i, chains[i][1])
		# ⚠️ 必须显式打开。这个开关默认 false，
		# 源码 _find_chain_collisions() 里 `const bool all = chain.enable_all_child_collisions;`
		# 为 false 时链只认 set_collision_path 显式指定的碰撞体 ——
		# 挂在模拟器下面的碰撞球/胶囊**不会自动生效**。
		sim.call("set_enable_all_child_collisions", i, true)
	print("[展示] 布料参数：重力 %.1f 硬度 %.3f 阻尼 %.2f 半径 %.3f 摆角 %.2f" % [
		gravity, stiffness, drag, radius, limit_angle])

	if wind_enabled:
		var wind = ClassDB.instantiate("BoneClothWind3D")
		wind.name = "HairWind"
		add_child(wind)
		wind.set("strength", wind_strength)
		wind.set("turbulence", wind_turbulence)
		wind.set("frequency", wind_frequency)
		# 朝角色吹（-Z 是风的吹向）
		wind.global_position = player.global_position + Vector3(0, 2.0, 3.0)
		wind.look_at(player.global_position + Vector3(0, 1.2, 0))
		sim.set("wind_sync", wind_sync)
		print("[展示] 风：强度 %.1f 湍流 %.1f 频率 %.1f" % [wind_strength, wind_turbulence, wind_frequency])

	if body_collision:
		_add_body_collisions(sim)

	if shoulder_collision:
		_add_shoulder_collision(sim, sk)

	if head_collision:
		var head := sk.find_bone("head.x")
		if head >= 0:
			var col = ClassDB.instantiate("BoneClothCollisionSphere3D")
			col.name = "HeadCollision"
			sim.add_child(col)
			col.set("bone_name", "head.x")
			col.set("radius", head_collision_radius)
			# 把球心从脖子抬到头的中心
			var bone_xf: Transform3D = sk.global_transform * sk.get_bone_global_pose(head)
			var center_world: Vector3 = bone_xf.origin + Vector3(0.0, head_center_offset, 0.0)
			col.set("position_offset", bone_xf.affine_inverse() * center_world)
			print("[展示] 头部碰撞球 半径 %.3f，球心上移 %.3f" % [head_collision_radius, head_center_offset])


## 躯干碰撞：按「裸体」mesh 实测的横截面堆一串球。
## 数据来源：tools/_body_size.gd 按 5cm 分层量半径（95 分位），
## 值是**相对 root.x 的高度**和半径，跟角色站在哪无关。
## 实测时 y=6.03/6.08 两层混进了张开的手臂（半径 0.677），已剔除并用手臂内侧的真实值。
const BODY_PROFILE := [
	# [相对 root.x 的高度(米), 半径(米)]
	[-0.06, 0.150],   # 胯
	[-0.01, 0.148],
	[0.04, 0.128],    # 腰
	[0.09, 0.120],
	[0.14, 0.091],    # 中腰最细处
	[0.19, 0.094],
	[0.24, 0.108],    # 胸下
	[0.29, 0.126],    # 胸围最大
	[0.34, 0.118],    # 上胸（原数据被手臂污染，取手臂内侧）
	[0.39, 0.112],
	[0.44, 0.098],    # 肩线
	[0.49, 0.075],    # 脖子
]

func _add_body_collisions(sim: Node) -> void:
	var sk: Skeleton3D = sim.get_parent() as Skeleton3D
	if sk == null:
		return
	var root_idx: int = sk.find_bone("root.x")
	if root_idx < 0:
		push_warning("[展示] 没有 root.x，跳过躯干碰撞")
		return

	var root_world: Vector3 = (sk.global_transform * sk.get_bone_global_pose(root_idx)).origin
	# 候选挂载骨骼，按高度从上到下列好，每次找离目标最近的那个
	var anchors: Array = []
	for bn in ["root.x", "spine_01.x", "spine_02.x", "spine_03.x", "neck.x"]:
		var idx: int = sk.find_bone(bn)
		if idx >= 0:
			anchors.append([bn, idx, (sk.global_transform * sk.get_bone_global_pose(idx)).origin])

	var added := 0
	for row in BODY_PROFILE:
		var dy: float = float(row[0]) * body_collision_scale
		var r: float = float(row[1]) * body_collision_scale
		var target := Vector3(root_world.x, root_world.y + dy, root_world.z)

		# 找最近的挂载骨骼
		var best_bone := ""
		var best_idx := -1
		var best_dist := 1e9
		for a in anchors:
			var d: float = absf((a[2] as Vector3).y - target.y)
			if d < best_dist:
				best_dist = d
				best_bone = a[0]
				best_idx = a[1]
		if best_idx < 0:
			continue

		# offset 必须给骨骼局部坐标
		var bone_xf: Transform3D = sk.global_transform * sk.get_bone_global_pose(best_idx)
		var local_off: Vector3 = bone_xf.affine_inverse() * target

		var col = ClassDB.instantiate("BoneClothCollisionSphere3D")
		col.name = "BodyCol_%02d" % added
		sim.add_child(col)
		col.set("bone_name", best_bone)
		col.set("radius", r)
		col.set("position_offset", local_off)
		added += 1

	print("[展示] 躯干碰撞球 %d 个（按 mesh 实测半径，缩放 %.2f）" % [added, body_collision_scale])


func _add_shoulder_collision(sim: Node, sk: Skeleton3D) -> void:
	var l: int = sk.find_bone("shoulder.l")
	var r: int = sk.find_bone("shoulder.r")
	if l < 0 or r < 0:
		push_warning("[展示] 没有 shoulder.l/.r，跳过肩膀碰撞")
		return
	var col = ClassDB.instantiate("BoneClothCollisionSphere3D")
	col.name = "ShoulderCollision"
	sim.add_child(col)
	col.set("bone_name", "shoulder.l")
	# 插件的镜像：一个节点同时覆盖左右对称部位
	col.set("mirror_bone_name", "shoulder.r")
	col.set("radius", shoulder_collision_radius)
	print("[展示] 肩膀碰撞球 半径 %.3f（左右镜像）" % shoulder_collision_radius)


## 扫出所有 spline 链：(根骨骼名, 末节骨骼名)
## 规律：父级不是 spline* 的 spline 骨骼 = 链根；没有 spline 子骨骼的 = 末节
func _find_hair_chains(sk: Skeleton3D) -> Array:
	var is_spline := func(n: String) -> bool: return n.begins_with("spline_")
	var roots: Array = []

	for b in sk.get_bone_count():
		var name: String = sk.get_bone_name(b)
		if not is_spline.call(name):
			continue
		var parent_name := ""
		var p := sk.get_bone_parent(b)
		if p >= 0:
			parent_name = sk.get_bone_name(p)
		if not is_spline.call(parent_name):
			roots.append(name)

	var chains: Array = []
	for root_name in roots:
		var cur: String = root_name
		var guard := 0
		while guard < 64:
			guard += 1
			var idx: int = sk.find_bone(cur)
			if idx < 0:
				break
			var next := ""
			for c in sk.get_bone_count():
				if sk.get_bone_parent(c) == idx and is_spline.call(sk.get_bone_name(c)):
					next = sk.get_bone_name(c)
					break
			if next == "":
				break
			cur = next
		chains.append([root_name, cur])
	return chains


## glb 实例化后 Skeleton3D 不一定在直接子节点上，要递归找
func _find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var r := _find_skeleton(c)
		if r != null:
			return r
	return null
