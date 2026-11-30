class_name CharAnim
## 角色骨骼动画的加载与「原地化」处理
## ============================================================
## 主角和敌人共用的两段动画：
##   待机  res://模型资源/动作/静态姿势01.glb
##   跑步  res://模型资源/动作/跑步3.glb
## 2026-11-13 换成 mixamo 的跑步3；2026-11-11 起跑步只有这一份 —— 原来的
## 「跑步起步 / 跑步过程 / 跑步停止」三段已删除，起步和停止都由 AnimationPlayer
## 的交叉淡化承担（见 player.gd）。
##
## 为什么能直接复用（不需要做骨骼重定向）：
##   1. 骨骼命名与主角、猪精**完全一致**（head.x / neck.x / shoulder.l / hand.l ...）
##   2. 节点结构**完全一致**：<场景根> > 根 > Skeleton3D
##   3. 所以轨道路径 "根/Skeleton3D:root.x" 在三个模型里解析结果一致
##      （AnimationPlayer 挂在场景根下，root_node 默认 ".." 即场景根）
##
## 【位移轨道不是世界米 —— 这条是「脚够不着地」的根源】
## 素材是按它自己那副骨架录的（root 静止高度 ≈0.99），而目标模型骨架在
## 自己的局部空间里可能完全是另一个尺度（旧主角 root 静止只有 0.548，
## 靠节点缩放 ×1.75 才变回 1.75m 的人）。
## 位移轨道里的米数**不随骨架一起缩**，原样套上去就成了「1.75m 的人迈 4 米的步」，
## 脚怎么够都不着地，只能靠把 speed_scale 压到 0.35 倍去凑。
## 所以一律走 load_inplace 做换算：k = 目标静止高度 / 素材锚点高度，
## 把所有位移轨道乘 k。乘完首帧 Y 正好落在目标静止高度上，不用再单独平移。
##
## ⚠️ 现在的 `跑步3.glb` **带位移**（root.x 从 z=-0.028 走到 z=+4.394，共 4.42 m）——
##    不是原地跑了。所以 `_lock_horizontal` 从"预防性的一步"变成了**必须的一步**，
##    没有它角色每跑一个循环就往前窜 4.4 米。
##    注意是"按到静止坐标"，不是"按到首帧值"：素材若从连续镜头里切出来，
##    首帧 Z 可能已经是它跑出去的距离，按首帧锁会把人往前顶。

const IDLE_PATH: String = "res://模型资源/动作/静态姿势01.glb"
const IDLE_NAME: String = "Armature|静态姿势01|Anima_Layer_remap"

## 跑步。主角和敌人共用这一份 —— 两套骨架的静止高度不同，
## 但 load_inplace 会各自按自己的 rest_root 换算出正确的缩放，所以共用没问题。
##
## ⚠️ 动画名**跟着素材走**：glb 里那条动画自带的名字是什么，这里就得写什么。
##    跑步3 是 mixamo 导出的，名字是 `Armature|mixamo_com|Layer0_remap`（0.967s）。
##    换素材后先用 `tools/probe_anim.gd` 把真实名字打出来对一遍 —— 对不上时
##    Godot 只警告不报错，表现是角色一动不动。
const RUN_PATH: String = "res://模型资源/动作/跑步3.glb"
const RUN_NAME: String = "Armature|mixamo_com|Layer0_remap"

## 跑步素材**按 1 倍速播放**时，视觉上对应的前进速度（米/秒）。
## 用途：speed_scale = 实际移速 / 本值。填错的唯一表现是**滑步**：
##   偏大 → 腿倒腾得比实际移动快，脚下像踩在跑步机上打滑
##   偏小 → 腿迈得很慢但人往前溜
## 觉得滑就调这一个数，别去动移速（那是玩法参数）。
##
## 跑步3 带真实位移：0.967s 走 4.423m = **4.573 m/s**。
## 这是素材作者设计腿部动作时假定的地速，直接用原始值 ——
## 不要乘 squash 系数：那条位移轨道会被 _lock_horizontal 整条按平，
## 对画面没有任何影响，视觉步幅只由骨骼旋转决定，而旋转不参与缩放。
const RUN_GROUND_SPEED: float = 4.573


## 一个模型 root 骨骼的静止坐标（模型局部空间）。
## 调用方必须传自己模型的真实值 —— 用错了角色就会整体悬空或陷进地里。
static func rest_root_of(model_root: Node) -> Vector3:
	var sk: Node = _find_skeleton(model_root)
	if sk == null:
		push_error("[CharAnim] 模型里找不到 Skeleton3D -> 无法对齐 root 位置")
		return Vector3.ZERO
	return _rest_of(sk)


## root.x 的静止坐标。找不到就报错返回零 —— 不拿别的骨骼顶替。
static func _rest_of(sk: Node) -> Vector3:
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
## anchor_y   ：这段动画的骨架高度基准（首帧 root.y），由 first_root_y() 取。
## model_root ：目标模型的根节点（主角是 ModelRoot，敌人是刷出来的那个 glb 根）。
##              **必须传**——不光是用来读 root.x 静止坐标，还要靠它把轨道路径
##              重指到目标模型实际的骨架上（见 _retarget 的说明）。
##
## 一律首尾相接无限循环（LOOP_LINEAR）—— 现在两段素材都是干净的循环：
## 待机是静态姿势，首末帧逐位相同；跑步实测首末帧最大旋转差 7.85°（在腿上，
## 0.767s 一个循环里这点差看不出来）。所以不再有「播完淡化重播」那条路。
## 换素材后如果接缝看得出来，先跑 tools/probe_loop.gd 量一下差多少度，
## 别直接加淡化 —— 淡化会吃掉每个循环的一段时长，步频会跟着变慢。
static func load_inplace(path: String, anim_name: String, anchor_y: float,
		model_root: Node) -> Animation:
	var an: Animation = _read(path, anim_name)
	if an == null:
		return null
	var sk: Node = _find_skeleton(model_root)
	if sk == null:
		push_error("[CharAnim] 目标模型里找不到 Skeleton3D -> 动画无处可挂")
		return null
	var rest: Vector3 = _rest_of(sk)
	an.loop_mode = Animation.LOOP_LINEAR
	_retarget(an, model_root.get_path_to(sk))
	_squash_tracks(an, squash(anchor_y, rest.y))
	_lock_horizontal(an, rest.x, rest.z)
	return an


## 【这里以前有一段「按绑定姿势差给每根骨骼补一个旋转」的换算，已删除】
##
## 它会把素材和模型骨架之间的坐标系差悄悄吃掉，看着"能用了"，其实把问题盖住了：
## 姿势到底对不对，从结果上再也看不出来。素材和模型对不上就该在素材上修，
## 不在运行时代偿。
##
## 换素材后如果某个部位姿势怪，直接拿数据看差多少，别在代码里补：
##   tools/probe_rest.gd —— 打印各文件 spine / neck / head 的静止朝向和位置
##   tools/probe_fidelity.gd —— 比"换算后全局朝向 vs 素材"
##
## 当前实测（2026-11-11，测的是跑步2）：跑步2 和 人物182 的 rest 差 spine 0.1°、
## neck 3.5°、head 3.6°，本来就不需要补偿。
## 换成跑步3 之后**没有重测** —— 觉得姿势怪就先跑上面两个探针，别在代码里补。


## 把每条轨道的**节点路径**重指到目标模型真实的骨架上。
##
## 动画素材的轨道写的是 `根/Skeleton3D:root.x` —— 其中的 `根` 是**导出那个模型时
## 场景里节点的名字**，不是骨骼名、更不是规范。换一批素材来源它就变了：
## 2026-11-11 换的 人物182 / 猪精001 这里叫 `root`。
##
## ⚠️ 名字对不上时 Godot **只警告不报错**（`couldn't resolve track`），
##    表现是角色一动不动、日志刷几百行 —— 而且旧模型的轨道照样"看起来能用"，
##    很容易以为素材坏了。所以这里完全不看素材写的是什么，一律按目标模型重写。
##
## 只保留轨道的属性部分（冒号右边，如 `root.x`），左边整段换成目标的骨架路径。
static func _retarget(an: Animation, sk_path: NodePath) -> void:
	var base: String = String(sk_path)
	for t in range(an.get_track_count()):
		var sub: String = an.track_get_path(t).get_concatenated_subnames()
		if sub == "":
			push_error("[CharAnim] 轨道 %d 没有属性名（%s）-> 无法重指到目标骨架" % [
				t, an.track_get_path(t)])
			continue
		an.track_set_path(t, NodePath("%s:%s" % [base, sub]))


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
		push_error("[CharAnim] %s 里没有动画 %s" % [path, anim_name])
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
## ⚠️ 不能把首帧值当基准。素材若从一段连续镜头里切出来，首帧的 Z 并不在原点：
##    曾经那段「跑步过程」首帧 Z 就是 1.48（它已经跑出去一米四了）。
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
