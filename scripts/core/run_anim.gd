class_name RunAnim
## 跑步动画的加载与「原地化」处理
## ============================================================
## 来源：res://模型资源/动作/跑步.glb
##   实测（Python 直接解析 glTF JSON）：meshes=0（纯动画文件，无网格）、
##   skins=1、nodes=60、animations=1、时长 2.3s、61 条轨道、影响 60 根骨骼。
##
## 为什么能直接复用（不需要做骨骼重定向）：
##   1. 骨骼命名与猪精、主角**完全一致**（head.x / neck.x / shoulder.l / hand.l ...）
##   2. 三者节点结构**完全一致**：<场景根> > 根 > Skeleton3D
##   3. 所以轨道路径 "根/Skeleton3D:root.x" 在三个模型里解析结果一致
##      （AnimationPlayer 挂在场景根下，root_node 默认 ".." 即场景根）
##
## ⚠️ 该动画**带前向位移**，不是原地跑：
##   root.x 的 POSITION_3D 轨道，2.3s 内 Z 从 0.001 → 5.156（约 5.15 米）
##   直接播会让角色一跳一跳往前窜。因此必须把 X/Z 锁到首帧，
##   只保留 Y 的上下起伏（0.817~0.897，幅度约 8cm）——那是跑步的自然起伏，不该丢。

const PATH: String = "res://模型资源/动作/跑步.glb"
const ANIM_NAME: String = "Armature|跑步|Anima_Layer_remap"
## 动画本身对应的移动速度：2.3s 跑 5.156m ≈ 2.24 m/s。
## 播放时用它把 speed_scale 对齐到实际移动速度，避免滑步。
const BASE_SPEED: float = 2.24


## 一个模型的 root 骨骼静止高度（模型局部空间）。
## 调用方必须传自己模型的真实值 —— 用错了角色就会整体悬空或陷进地里。
static func rest_root_y_of(model_root: Node) -> float:
	var sk: Node = _find_skeleton(model_root)
	if sk == null:
		push_error("[RunAnim] 模型里找不到 Skeleton3D -> 无法对齐 root 高度")
		return 0.0
	for i in range(sk.get_bone_count()):
		if sk.get_bone_name(i) == "root.x":
			return sk.get_bone_rest(i).origin.y
	push_error("[RunAnim] Skeleton3D 里没有 root.x 骨骼 -> 无法对齐 root 高度")
	return 0.0


static func _find_skeleton(n: Node) -> Node:
	if n.get_class() == "Skeleton3D":
		return n
	for c in n.get_children():
		var r: Node = _find_skeleton(c)
		if r != null:
			return r
	return null


## 取一份「原地化」后的动画副本（原资源不受影响）
## rest_root_y：目标模型 root.x 骨骼的静止 Y，由 rest_root_y_of() 取。
static func load_inplace(rest_root_y: float) -> Animation:
	var scene: PackedScene = load(PATH)
	var root: Node = scene.instantiate()
	var ap: AnimationPlayer = root.get_node("AnimationPlayer") as AnimationPlayer
	var src: Animation = ap.get_animation(ANIM_NAME)
	var out: Animation = src.duplicate()
	out.loop_mode = Animation.LOOP_LINEAR
	_rebase_root_y(out, rest_root_y)
	_lock_horizontal(out)
	return out


## 把 root 骨骼的 Y 整体平移到目标模型的静止高度。
##
## ⚠️ 这条是「角色悬空」的真正原因：跑步动画是按约 1.75m 人形做的，
##    root.x 静止 Y ≈ 0.896；而猪精的 root.x 静止 Y 只有 0.529。
##    原样套上去，整只猪被抬高 0.367m，再乘 MODEL_SCALE(1.575) = **悬空 0.578m**。
##    主角同理（0.548 → 抬高约 0.35m）。
##    这里把首帧的 Y 对齐到目标静止高度，只保留之后的相对起伏（跑动时的上下颠簸）。
static func _rebase_root_y(an: Animation, rest_root_y: float) -> void:
	for t in range(an.get_track_count()):
		if an.track_get_type(t) != Animation.TYPE_POSITION_3D:
			continue
		if an.track_get_path(t).get_subname(0) != "root.x":
			continue
		var base: Vector3 = an.track_get_key_value(t, 0)
		var shift: float = rest_root_y - base.y
		for k in range(an.track_get_key_count(t)):
			var v: Vector3 = an.track_get_key_value(t, k)
			an.track_set_key_value(t, k, Vector3(v.x, v.y + shift, v.z))


## 把 root.x 位移轨道的 X/Z 锁到首帧，只保留 Y 起伏
static func _lock_horizontal(an: Animation) -> void:
	for t in range(an.get_track_count()):
		if an.track_get_type(t) != Animation.TYPE_POSITION_3D:
			continue
		if an.track_get_path(t).get_subname(0) != "root.x":
			continue
		var base: Vector3 = an.track_get_key_value(t, 0)
		for k in range(an.track_get_key_count(t)):
			var v: Vector3 = an.track_get_key_value(t, k)
			an.track_set_key_value(t, k, Vector3(base.x, v.y, base.z))
