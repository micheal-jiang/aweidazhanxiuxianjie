class_name CharAnim
## 角色骨骼动画的加载与「原地化」处理
## ============================================================
## 主角只有两段：站住的待机，和跑动。站<->跑之间的过渡不靠动画片段，
## 交给 AnimationPlayer 的交叉淡化（play(名字, 秒数)）自己混。
##   待机  res://模型资源/动作/静态姿势01.glb
##   跑步  res://模型资源/动作/跑步过程.glb
## 敌人（猪精）用旧的一段式 res://模型资源/动作/跑步.glb。
##
## 为什么能直接复用（不需要做骨骼重定向）：
##   1. 骨骼命名与主角、猪精**完全一致**（head.x / neck.x / shoulder.l / hand.l ...）
##   2. 节点结构**完全一致**：<场景根> > 根 > Skeleton3D
##   3. 所以轨道路径 "根/Skeleton3D:root.x" 在三个模型里解析结果一致
##      （AnimationPlayer 挂在场景根下，root_node 默认 ".." 即场景根）
##
## 【位移轨道不是世界米 —— 这条是「脚够不着地」的根源】
## 素材是按它自己那副骨架录的（root 静止高度 ≈0.98），而目标模型骨架在
## 自己的局部空间里可能完全是另一个尺度（旧主角 root 静止只有 0.548，
## 靠节点缩放 ×1.75 才变回 1.75m 的人）。
## 位移轨道里的米数**不随骨架一起缩**，原样套上去就成了「1.75m 的人迈 4 米的步」，
## 脚怎么够都不着地，只能靠把 speed_scale 压到 0.35 倍去凑。
## 所以一律走 load_inplace 做换算：k = 目标静止高度 / 素材锚点高度，
## 把所有位移轨道乘 k。乘完首帧 Y 正好落在目标静止高度上，不用再单独平移。
##
## ⚠️ 跑步动画**带前向位移**（0.933s 走 4.55m），
##    直接播会让角色一跳一跳往前窜，必须把 X/Z 按到静止坐标上。
##    注意是"按到静止坐标"，不是"按到首帧值"——素材是从连续镜头里切出来的，
##    首帧 Z 就是它已经跑出去的距离（1.48m），按首帧锁会把人往前顶一米四。
##    待机动画的 X/Z 抖动只有毫米级，但同样走这条 —— 不留两套处理。

const IDLE_PATH: String = "res://模型资源/动作/静态姿势01.glb"
const IDLE_NAME: String = "Armature|静态姿势01|Anima_Layer_remap"

## ⚠️ 这一段不是干净的循环：首帧和末帧手差 53°、脚差 28°（腿基本对得上）。
##    所以加载时传 loop=false，由调用方「播完再淡化重播」，接缝摊进那次淡化里。
const RUN_PATH: String = "res://模型资源/动作/跑步过程.glb"
const RUN_NAME: String = "Armature|跑步过程|Anima_Layer_remap"

## 敌人继续用旧的一段式跑步。
const ENEMY_RUN_PATH: String = "res://模型资源/动作/跑步.glb"
const ENEMY_RUN_NAME: String = "Armature|跑步|Anima_Layer_remap"


## 一个模型 root 骨骼的静止坐标（模型局部空间）。
## 调用方必须传自己模型的真实值 —— 用错了角色就会整体悬空或陷进地里。
static func rest_root_of(model_root: Node) -> Vector3:
	var sk: Node = _find_skeleton(model_root)
	if sk == null:
		push_error("[CharAnim] 模型里找不到 Skeleton3D -> 无法对齐 root 位置")
		return Vector3.ZERO
	for i in range(sk.get_bone_count()):
		if sk.get_bone_name(i) == "root.x":
			return sk.get_bone_rest(i).origin
	push_error("[CharAnim] Skeleton3D 里没有 root.x 骨骼 -> 无法对齐 root 位置")
	return Vector3.ZERO


static func _find_skeleton(n: Node) -> Node:
	if n.get_class() == "Skeleton3D":
		return n
	for c in n.get_children():
		var r: Node = _find_skeleton(c)
		if r != null:
			return r
	return null


## 某段动画首帧的 root.y（源数据原始值，未做换算）。
## 它就是 load_inplace 的 anchor_y —— 素材骨架的高度基准。
static func first_root_y(path: String, anim_name: String) -> float:
	var an: Animation = _read(path, anim_name)
	if an == null:
		return 0.0
	var t: int = _root_pos_track(an)
	if t < 0:
		push_error("[CharAnim] %s 没有 root.x 位移轨道 -> 拿不到首帧高度" % path)
		return 0.0
	return (an.track_get_key_value(t, 0) as Vector3).y


## 某段动画自身隐含的地速（米/秒，世界空间）。用途：把 speed_scale 对齐到真实移速，避免滑步。
##
## 位移轨道是**源骨架空间**的数值，要两次换算才是世界米：
##   1. × squash(rest_root_y, anchor_y) 换到目标骨架空间（见 load_inplace 的说明）
##   2. × model_scale 换到世界空间（模型节点的缩放）
## ⚠️ 必须在 load_inplace 之前取 —— 加载器会把 X/Z 锁掉，之后量不出位移。
static func travel_speed(path: String, anim_name: String,
		anchor_y: float, rest_root_y: float, model_scale: float) -> float:
	var an: Animation = _read(path, anim_name)
	if an == null:
		return 1.0
	if an.length <= 0.0001:
		push_error("[CharAnim] %s 的 %r 长度为 0 -> 算不出地速" % [path, anim_name])
		return 1.0
	var t: int = _root_pos_track(an)
	if t < 0:
		push_error("[CharAnim] %s 没有 root.x 位移轨道 -> 算不出地速" % path)
		return 1.0
	var a: Vector3 = an.track_get_key_value(t, 0)
	var b: Vector3 = an.track_get_key_value(t, an.track_get_key_count(t) - 1)
	var dist: float = Vector2(b.x, b.z).distance_to(Vector2(a.x, a.z))
	return dist * squash(anchor_y, rest_root_y) * model_scale / an.length


## 素材骨架空间 -> 目标骨架空间的换算系数。
##
## 素材是按它自己那副骨架录的：root 静止高度约 0.97~1.06（≈1.75m 的人）。
## 目标模型（主角 / 猪精）的骨架在**自己的局部空间**里可能只有 0.55 高，
## 靠节点缩放 ×1.75 才变回 1.75m。位移轨道里的米数不会跟着骨架一起缩，
## 原样套上去就成了「1.75m 的人迈 4 米的步」，脚怎么够都不着地，只能疯狂滑。
##
## 所以按 root 静止高度之比把整段位移缩一遍 —— 顺带把高度也对齐了：
## 首帧 Y 乘完正好等于目标骨架的静止高度，不需要再单独平移。
static func squash(anchor_y: float, rest_root_y: float) -> float:
	if absf(anchor_y) < 0.0001:
		push_error("[CharAnim] 锚点高度是 0 -> 算不出骨架换算系数")
		return 1.0
	return rest_root_y / anchor_y


## 取一份「原地化」后的动画副本（原资源不受影响）。
##
## anchor_y  ：这段动画的骨架高度基准（首帧 root.y），由 first_root_y() 取。
## rest_root ：目标模型 root.x 骨骼的静止坐标，由 rest_root_of() 取。
## loop      ：true = 首尾相接无限循环；false = 播一次就结束（要 animation_finished）
##             ⚠️ 「跑步过程」传的是 false。实测它首帧和末帧不是同一副姿势
##                （手差 53°、脚差 28°，腿基本对得上），硬循环每 0.93s 会抽一下；
##                交给调用方「播完再淡化重播」，接缝就被摊进那次淡化里。
##                待机是真正的静态循环，首末帧逐位相同，传 true。
static func load_inplace(path: String, anim_name: String, anchor_y: float,
		rest_root: Vector3, loop: bool) -> Animation:
	var an: Animation = _read(path, anim_name)
	if an == null:
		return null
	an.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
	_squash_tracks(an, squash(anchor_y, rest_root.y))
	_lock_horizontal(an, rest_root.x, rest_root.z)
	return an


## 读一份动画副本。调用方负责后续处理；出错返回 null（并 push_error 暴露出来）。
static func _read(path: String, anim_name: String) -> Animation:
	var scene: PackedScene = load(path)
	if scene == null:
		push_error("[CharAnim] 打不开 %s" % path)
		return null
	var root: Node = scene.instantiate()
	var ap: AnimationPlayer = root.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if ap == null:
		push_error("[CharAnim] %s 里没有 AnimationPlayer" % path)
		root.free()
		return null
	var src: Animation = ap.get_animation(anim_name)
	if src == null:
		push_error("[CharAnim] %s 里没有动画 %r" % [path, anim_name])
		root.free()
		return null
	var out: Animation = src.duplicate()
	root.free()
	return out


## root.x 的位移轨道下标，没有返回 -1
static func _root_pos_track(an: Animation) -> int:
	for t in range(an.get_track_count()):
		if an.track_get_type(t) != Animation.TYPE_POSITION_3D:
			continue
		if an.track_get_path(t).get_subname(0) == "root.x":
			return t
	return -1


## 把所有位移轨道整体缩放到目标骨架空间。
## 不止 root.x —— 拉伸骨 / 辅助骨也可能带位移键，只缩一根会让人从骨头缝里散开。
static func _squash_tracks(an: Animation, k: float) -> void:
	for t in range(an.get_track_count()):
		if an.track_get_type(t) != Animation.TYPE_POSITION_3D:
			continue
		for i in range(an.track_get_key_count(t)):
			var v: Vector3 = an.track_get_key_value(t, i)
			an.track_set_key_value(t, i, v * k)


## 把 root.x 位移轨道的 X/Z 按到模型的静止位置上，只保留 Y 起伏。
##
## ⚠️ 不能把首帧值当基准。素材是从一段连续镜头里切出来的，首帧的 Z 并不在原点：
##    跑步过程这段首帧 Z 就是 1.48（它已经跑出去一米四了）。
##    按首帧锁死 = 整只角色被往前顶一米四，肉眼看到的是一跑起来人就窜到镜头前。
##    所以 X/Z 一律按到静止坐标（root.x 的静止 X/Z 是 0）。
static func _lock_horizontal(an: Animation, rest_x: float, rest_z: float) -> void:
	var t: int = _root_pos_track(an)
	if t < 0:
		push_error("[CharAnim] 动画里没有 root.x 位移轨道 -> 无法原地化")
		return
	for k in range(an.track_get_key_count(t)):
		var v: Vector3 = an.track_get_key_value(t, k)
		an.track_set_key_value(t, k, Vector3(rest_x, v.y, rest_z))
