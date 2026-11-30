extends Node3D
## 敌人管理器
## 架构：SoA 数据数组（两档怪共用一套索引空间）+ 两条独立节点池 + 均匀网格
## ============================================================
## 【全局团队规范】敌人不在物理层、没有 Area3D/CollisionShape3D。
## 因此 RayCast3D / intersect_ray() / intersect_shape() 一律打不到敌人。
## 所有对敌查询（命中、AoE、罗盘、最近目标）必须走本类的 API。
## ============================================================
## 【两个池：普通 / 精英】
##   普通池 槽位 0 .. MAX_ENEMIES-1    猪精
##   精英池 槽位 MAX_ENEMIES .. SLOTS-1  大象精
## 索引空间是**一套**：数据列、状态列、查询 API 全都只认一个下标。
## 池只决定「从哪条空闲链取号」和「体型参数取哪一档」，其余逻辑完全共用。
## 这样 hit / AoE / 罗盘这些查询不必区分池，扫一遍 _active 就够。
## ============================================================
## 【渲染层：独立节点池】
## 2026-11-01 抛弃 chunk 化 MultiMesh，改用独立节点，原因：
##   1. 敌人换成蒙皮网格（猪精 / 大象精都有 JOINTS_0/WEIGHTS_0），
##      MultiMesh 无法承载蒙皮网格。
##   2. 两者 animations = 0（无动画），所以不需要 VAT 烘焙管线，
##      独立节点也不会退化成"为了动画而牺牲数量"。
##   3. 独立节点让每只怪能独立朝向玩家、独立受击闪白、独立现形/死亡表现。
##
## 模型实测尺寸（glTF accessor min/max）：
##   猪精001  高 0.971191，min.y = 0（和旧猪精逐位相同，只是换了网格/贴图）
##   大象精   高 0.958496，min.y = 0
## **两者模型原点都在脚底**，所以落地不用额外偏移，节点 y 直接就是脚底高度。
## 大象精骨架比猪精多 4 根 spline_01~04.x（鼻子 / 獠牙），跑步动画用到的
## 31 根骨骼它一根不缺 —— 可以直接套主角那段 res://模型资源/动作/跑步3.glb。

## 小妖池：多种模型混着出。骨架与猪精同构（54 根核心骨骼名一致），
## 多出来的手指骨 char_anim 会自动忽略。
## ⚠️ 只选**体型接近**的（原始高度 0.94~0.99 米），
##    否则统一的 BODY_SCALE 会让大的顶天、小的缩地。
const ENEMY_SCENES: Array = [
	"res://模型资源/猪精/猪精001.glb",          # 0.971  ← 基准
	"res://模型资源/狮驼岭/牛精.glb",            # 0.95
	"res://模型资源/狮驼岭/狮子精.glb",          # 0.96
	"res://模型资源/狮驼岭/骆驼精.glb",          # 0.98
	"res://模型资源/狮驼岭/小妖01.glb",          # 0.94
	"res://模型资源/狮驼岭/小妖02.glb",          # 0.92
	"res://模型资源/狮驼岭/鸟精.glb",            # 0.98
]

## 精英池：体型明显更大的。
const ELITE_SCENES: Array = [
	"res://模型资源/狮驼岭/大象精.glb",          # 0.9585  ← 基准（2.25 米）
	"res://模型资源/狮驼岭/大鹏精.glb",          # 0.95
	"res://模型资源/狮驼岭/蓝色牛精.glb",        # 0.96
]
const Strokes := preload("res://风格化处理/描边.gd")
const Toon := preload("res://风格化处理/卡通材质.gd")

## 普通池容量。波次表最高 total_cap = 220，留 20 余量
const MAX_ENEMIES: int = 240

## 测试场用：冻住所有敌人的移动和击退。靶子站在原地挨打，方便量数值。
@export var frozen: bool = false
## 精英池容量。波次表最高 elite_cap = 8，留 4 余量
const MAX_ELITES: int = 12
## 两池共用一套 SoA 索引空间：0..MAX_ENEMIES-1 是普通，之后是精英。
## 这样所有数据列、状态列、查询 API 都只认一个下标，不必区分池。
const SLOTS: int = MAX_ENEMIES + MAX_ELITES

const KIND_NORMAL: int = 0
const KIND_ELITE: int = 1

## 两档体型的**全部**差异就这两个数组（下标 = KIND_*）。
##   BODY_H     : 站立高度（世界空间米）= 模型自身高度 × 节点缩放
##   BODY_SCALE : 节点缩放
## 猪精   0.971191 × 1.575 = 1.5296
## 大象精 0.958496 × 2.350 = 2.2525
##
## 命中球半径 / 互推半径 / 出生上升量 / 身体中心高度 / 瞄准抬头量 全部由 BODY_H 派生，
## 所以以后换更大的怪，只要改这两个数，不用再去追那一堆 0.65 / 0.76 / 0.9。
const BODY_H: Array = [1.5296, 2.2525]
const BODY_SCALE: Array = [1.575, 2.35]

## 互推半径：让两只猪**刚刚贴住**的距离的一半（猪精身宽 1.58）。
## 设成 1.00 时队形稳定在最近邻 1.53 m —— 身体基本不插进去，也不会留空隙。
## ⚠️ 曾经是 1.275，那是"身体之间还要留 1 米空气"。200 只按 1.275 要占 1021 m²
## （半径 18 m 的圆），而出生环才 9~11 m —— 从第一帧就不可能满足，分离力永远顶满，
## 敌人永久翻涌（实测贴身每秒走 4.58 m，是追击速度的两倍）。
## ⚠️ 但队形实际落点会比 2×半径 再压进去 0.4 m 左右（整群互相顶的连锁效应），
## 所以半径按"想要的间距 / 2 + 0.2"取，不是直接按身宽取。
const SEPARATION_RADIUS: float = 1.00
## 分离位移的推进速率（1/s）：位移 = 重叠深度 × 本值 × delta。
## 原来是个 5.0 的"力"，一次能推出 0.1 m 以上，比真实重叠还深 —— 推过头就得往回推，
## 于是来回弹。现在按速率算，重叠越深推得越快、重叠消失就自动归零，不会过冲。
const SEPARATION_RATE: float = 10.0
## 击退衰减系数（1/秒）。位移总量 ≈ 初速 / 这个值：
## 初速 6 → 推出去 0.75 米。调大 = 推得更近就停，调小 = 飞得更远。
const KB_DAMPING: float = 8.0
## 精英的击退抗性。它得是块"推不动"的墙，否则大怪会被小技能推着走。
const KB_ELITE_RESIST: float = 0.35
## 敌人靠到 `命中半径 + 这个余量` 之内就不再全力冲 —— 他们应该站住打你。
## 没有它，追击和分离会永远互相顶：贴身的人一直在前进，永远踩着分离力，永远在动。
const STOP_PAD: float = 0.30
## 从停止距离再往外这么远，速度才升回满速。给的是缓坡不是台阶，
## 否则一圈敌人会在同一半径上速度突变，看起来像集体抽搐一下。
const STOP_RAMP: float = 1.50
## 贴到最近时保留的速度比例。**不能是 0** —— 速度归零后跑步动画会原地定住，
## 一只定在半步姿势的猪比在动还难看。
const STOP_MIN_RATIO: float = 0.22
const SPAWN_IN_TIME: float = 0.40     # 0.4s 三段式现形
## 现形时从地下多少米升上来 —— 按身高取比例，这样 2.25m 的大象精也能整只藏进地面以下。
## 0.588 * 1.53m ≈ 0.90m，和原来猪精的死数字一致。
const SPAWN_RISE_RATIO: float = 0.588
## 瞄准点比身体中心再高多少，按身高比例给 —— 换大模型自动跟着长，
## 不用再维护一个死数字。0.42 * 1.53m ≈ 0.64m，正好是猪精的头。

## 贴身伤害判定半径 = 命中球半径 + 这个余量。
## 普通怪 0.65 + 0.25 = 0.90，就是原来那个写死的 0.81 平方。
const CONTACT_PAD: float = 0.25
const BOB_UP: float = 0.06            # 跑动颠簸只向上，避免脚底穿地
## ⚠️ 跑步素材的「1 倍速对应多少米/秒」只有一处定义：CharAnim.RUN_GROUND_SPEED。
## 主角和敌人共用同一份动画，这个基准也必须共用 —— 各写一份迟早对不上。
const RenderLayers := preload("res://scripts/core/render_layers.gd")
const TerrainHeight := preload("res://scripts/core/terrain_height.gd")

@export var move_speed: float = 2.25     # 原 4.5，现为 1/2
@export var contact_damage: float = 6.0
## 普通怪的命中球半径。精英按身高等比放大，不需要单独配。
@export var hit_radius: float = 0.65  # 随模型放大：半宽约 0.79，0.35 的判定球明显偏小
@export var arena_radius: float = 240.0
## ⚠️ 临时：卡牌测试期提高到 10 倍，正式平衡时改回 2.0
@export var exp_drop: float = 20.0

## 敌人被击杀：pos 为死亡位置，exp_amount 为掉落经验
signal enemy_killed(pos: Vector3, exp_amount: float)
## 精英死亡。宝箱掉落挂这里 —— 普通怪不掉箱子，否则满地图都是
signal elite_killed(pos: Vector3)
## 任何敌人死亡，只用于视觉（碎片）。和上面两个分开是为了不让
## 「掉东西」和「播特效」绑在一个信号上，以后加尸体、加死亡音效都从这里接。
signal enemy_died(pos: Vector3, is_elite: bool)

## 外部注入的击杀回调（可选，优先级低于信号）
var _on_kill_cb: Callable = Callable()


func set_on_kill(cb: Callable) -> void:
	_on_kill_cb = cb

var _px: PackedFloat32Array
var _py: PackedFloat32Array
var _pz: PackedFloat32Array
var _hp: PackedFloat32Array
## 刷出来时的满血值。残血斩杀类（焚尽）要用比例，不能拿当前 HP 猜。
var _hp_max: PackedFloat32Array
## 击退速度（米/秒）。和追击是叠加关系：这一帧先按追击走，再加上击退位移。
## 用速度而不是位移，是为了让它能自然衰减 —— 一次性位移看起来像瞬移。
var _kbx: PackedFloat32Array
var _kbz: PackedFloat32Array
var _bob: PackedFloat32Array
var _spawn_t: PackedFloat32Array
var _flash: PackedFloat32Array
var _alive: PackedByteArray
## 每只的体型派生列。全部在 _ready() 里按 BODY_H 算一次，之后每帧只读数组不查表。
var _h: PackedFloat32Array          # 站立高度（米）
var _hr: PackedFloat32Array         # 命中球半径
var _sep: PackedFloat32Array        # 互推半径
var _kind: PackedByteArray          # KIND_NORMAL / KIND_ELITE
## 本帧实际的移速倍率（状态减速 × 到达系数）。跑步动画的播放速度要跟着它走，
## 否则贴到玩家身边、速度已经降到 22% 的敌人会保持满速原地踏步。
var _walk_f: PackedFloat32Array
var _ss: PackedFloat32Array          # 已写进 AnimationPlayer 的 speed_scale（避免每帧重复写）
var _active: Array = []
## 两个池各自一条空闲链。普通怪只能拿普通槽位、精英只能拿精英槽位 ——
## 混用会让 _h / _kind / 节点模型全部对不上。
var _free_normal: Array = []
var _free_elite: Array = []
var _nodes: Array = []                # 槽位 -> 敌人节点
var _mats: Array = []                 # 槽位 -> 独立材质副本（受击闪白要逐只独立）
var _aps: Array = []                  # 槽位 -> AnimationPlayer（只在存活时播放）
## 档位 -> 跑步动画时长。spawn 时按它随机相位起跑，不然几百只会整齐划一地同步抬腿。
var _anim_len: Array = [0.0, 0.0]
## 档位 -> 满速时的 speed_scale（= move_speed / 动画自身的地面速度）。
## 大模型每步跨得更远，同一个世界速度下它抬腿的频率就应该更低。
var _base_ss: Array = [0.0, 0.0]
var _grid = null
var _nbr: Array = []
var _player: Node3D = null
var _ground: RefCounted = null   # 地形高度场，set_terrain() 时建好；贴地全靠它

# ---------------- 状态系统（SoA 并行列）----------------
## 每种状态一列，槽位由 register_status() 依次分配。
## 为什么按列存而不是每只敌人挂一个 Dictionary：
##   敌人本来就没有节点，240 只 × 每人一个 Dictionary 会在每帧衰减时产生大量分配；
##   按列存就是 PackedFloat32Array 下标访问，和 _hp 一个待遇。
##
## 存储是「一维扁平」的：下标 = slot * SLOTS + 敌人索引。
## 用扁平一维而不是 Array[PackedFloat32Array]，是因为后者改一个元素要走 COW 回写，
## 写法又长又容易漏，扁平数组直接下标赋值即可。
var _status_defs: Array = []                 # slot -> StatusDef / Resource
var _slot_count: int = 0
var _st_time: PackedFloat32Array = PackedFloat32Array()    # 剩余时间，<=0 表示没有该状态
var _st_stack: PackedInt32Array = PackedInt32Array()       # 层数
var _st_tick: PackedFloat32Array = PackedFloat32Array()    # 距下一跳的倒计时


## 注入地形并建高度场。
## 之后所有贴地都走 CPU 查表 + 双线性插值，**不再每帧调 TerraBrush 的
## getHeightAtPosition** —— 那是 1 m 最近邻，坡上每米跳 0.575 m，敌人会一顿一顿。
func set_terrain(t: Node) -> void:
	_ground = TerrainHeight.new()
	_ground.build(t)


## 地形被局部改动后同步 CPU 高度场 —— 不调的话整群敌人会站在旧高度上（悬空 / 埋地）。
## 区域用纹素下标给，实际同步在 TerrainHeight.patch_rect() 里。
func patch_ground(img: Image, ix0: int, iz0: int, ix1: int, iz1: int) -> void:
	if _ground == null:
		push_error("[EnemyManager] 地形没注入 -> 无法同步高度场")
		return
	_ground.patch_rect(img, ix0, iz0, ix1, iz1)


func _ground_y(x: float, z: float) -> float:
	return _ground.height_at(x, z)


func _ready() -> void:
	_px = PackedFloat32Array(); _px.resize(SLOTS)
	_py = PackedFloat32Array(); _py.resize(SLOTS)
	_pz = PackedFloat32Array(); _pz.resize(SLOTS)
	_hp = PackedFloat32Array(); _hp.resize(SLOTS)
	_kbx = PackedFloat32Array(); _kbx.resize(SLOTS)
	_kbz = PackedFloat32Array(); _kbz.resize(SLOTS)
	_bob = PackedFloat32Array(); _bob.resize(SLOTS)
	_hp_max = PackedFloat32Array(); _hp_max.resize(SLOTS)
	_spawn_t = PackedFloat32Array(); _spawn_t.resize(SLOTS)
	_flash = PackedFloat32Array(); _flash.resize(SLOTS)
	_alive = PackedByteArray(); _alive.resize(SLOTS)
	_h = PackedFloat32Array(); _h.resize(SLOTS)
	_hr = PackedFloat32Array(); _hr.resize(SLOTS)
	_sep = PackedFloat32Array(); _sep.resize(SLOTS)
	_kind = PackedByteArray(); _kind.resize(SLOTS)
	_walk_f = PackedFloat32Array(); _walk_f.resize(SLOTS)
	_ss = PackedFloat32Array(); _ss.resize(SLOTS)

	# 体型派生列：只在这里算一次。
	# 命中球 / 互推半径跟着身高线性放大，这样普通怪身上那套手感数字直接沿用，
	# 精英不用另配一份 —— 换模型只要改 BODY_H。
	var h0: float = BODY_H[KIND_NORMAL]
	for i in range(SLOTS):
		var kind: int = KIND_ELITE if i >= MAX_ENEMIES else KIND_NORMAL
		var h: float = BODY_H[kind]
		_kind[i] = kind
		_h[i] = h
		_hr[i] = hit_radius * h / h0
		_sep[i] = SEPARATION_RADIUS * h / h0

	_free_normal.clear()
	_free_elite.clear()
	for i in range(MAX_ENEMIES - 1, -1, -1):
		_free_normal.append(i)
	for i in range(MAX_ELITES - 1, -1, -1):
		_free_elite.append(MAX_ENEMIES + i)

	_nodes.resize(SLOTS)
	_mats.resize(SLOTS)
	_aps.resize(SLOTS)

	_grid = load("res://scripts/core/spatial_grid.gd").new(4.0)
	_build_pool()


func set_player(p: Node3D) -> void:
	_player = p


## 建两个节点池。
## 建节点池：instantiate 一次拿到模板，其余 duplicate（比逐个 instantiate 快得多）。
## 每只一份材质副本 —— 受击闪白必须逐只独立，共享材质会导致一只挨打全场一起闪。
## 描边 / 卡通就在这里一起做：材质本来就是逐只新建的，顺手挂个 next_pass 就行，
## 不用事后再遍历一遍场景。
func _build_pool() -> void:
	_pool_one(KIND_NORMAL, MAX_ENEMIES, ENEMY_SCENES, "Enemy")
	_pool_one(KIND_ELITE, MAX_ELITES, ELITE_SCENES, "Elite")


func _pool_one(kind: int, count: int, paths: Array, prefix: String) -> void:
	var base_slot: int = 0 if kind == KIND_NORMAL else MAX_ENEMIES
	# 每种模型 instantiate 一个模板，之后按槽位轮流 duplicate。
	# 单个模板 duplicate N 次最快，但那样全场只有一种怪。
	var templates: Array = []
	for p in paths:
		var scn: PackedScene = load(p)
		if scn == null:
			push_error("[EnemyManager] 模型加载失败：%s" % p)
			continue
		templates.append(scn.instantiate())
	if templates.is_empty():
		push_error("[EnemyManager] %s 池一个模型都没加载成功" % prefix)
		return
	var tier: int = Strokes.Tier.ELITE if kind == KIND_ELITE else Strokes.Tier.NORMAL

	# 阶段 1：复制模型节点 + 准备独立材质。
	# ⚠️ 必须和「加 AnimationPlayer」分开：一旦先给 first 挂了 AnimationPlayer，
	#    后面的 first.duplicate() 会把它一起复制，导致每只身上叠出多个 AnimationPlayer。
	for i in range(count):
		var ti: int = i % templates.size()
		# 前 N 个直接用模板本体，剩下的 duplicate
		var n: Node3D = templates[ti] if i < templates.size() else templates[ti].duplicate()
		var slot: int = base_slot + i
		n.name = "%s%d" % [prefix, i]
		n.visible = false
		add_child(n)
		# 贴花只投地形层。敌人必须站在别的层，否则爆炸后会整只被染上痕迹的颜色
		_set_render_layer(n, RenderLayers.CHARACTER)

		var mi: MeshInstance3D = _find_mesh_instance(n)
		if mi.mesh.get_surface_count() != 1:
			push_error("[EnemyManager] %s 有 %d 个 surface -> material_override 只能套一份贴图，卡通材质会串色" % [
				n.name, mi.mesh.get_surface_count()])
		var base: Material = mi.get_surface_override_material(0)
		if base == null:
			base = mi.mesh.surface_get_material(0)
		# 每只一份材质实例：受击闪白要逐只独立，共享材质会导致一只挨打全场一起闪。
		# 卡通 + 描边在这里一次做完 —— 材质本来就要逐只新建，不用事后再遍历一遍场景。
		var mat: ShaderMaterial = Toon.build(base, n.name)
		if mat != null:
			Strokes.apply(mat, tier)
			mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

		_nodes[slot] = n
		_mats[slot] = mat

	# 阶段 2：挂跑步动画。
	# 两档共用同一份 res://模型资源/动作/跑步3.glb —— 大象精骨架比猪精多 4 根
	# spline_01~04.x（鼻子 / 獠牙），而这段动画用到的骨骼大象精一根不缺，
	# 所以轨道路径可以原样复用，不需要重定向。
	# 但**静止高度不同**，char_anim 里那个骨架换算系数必须各算各的，否则脚够不着地。
	# ⚠️ **每个模型模板单独算一份动画**。
	# char_anim.load_inplace 里会把轨道路径重指到传入模型的骨架实际路径
	# （_retarget -> model_root.get_path_to(skeleton)）。
	# 猪精的骨架是 root/Skeleton3D，其他模型是 根/Skeleton3D ——
	# 如果只按第一个实例算一份共享给所有人，**只有第一个模型能动，其余全站着**。
	var anchor_y: float = CharAnim.first_root_y(CharAnim.RUN_PATH, CharAnim.RUN_NAME)
	var libs: Array = []
	for tmpl in templates:
		var anim: Animation = CharAnim.load_inplace(
			CharAnim.RUN_PATH, CharAnim.RUN_NAME, anchor_y, tmpl)
		if anim == null:
			push_error("[EnemyManager] 给模型 %s 加载跑步动画失败" % tmpl.name)
			libs.append(null)
			continue
		var lib := AnimationLibrary.new()
		lib.add_animation("run", anim)
		libs.append(lib)
	_anim_len[kind] = (libs[0] as AnimationLibrary).get_animation("run").length if libs[0] != null else 1.0

	for i in range(count):
		var slot: int = base_slot + i
		var ti: int = i % templates.size()
		var lib = libs[ti]
		if lib == null:
			_aps[slot] = null
			continue
		var ap := AnimationPlayer.new()
		ap.name = "RunAnim"
		_nodes[slot].add_child(ap)
		ap.add_animation_library("", lib)
		# 播放速度按「素材 1 倍速 = RUN_GROUND_SPEED 米/秒」换算，见常量处的说明。
		# ⚠️ 不能用素材位移轨道反推地速 —— 原地跑素材的位移是空的，
		#    除出来是 0.0015 m/s，倍率会变成 1540（动画每 0.5 毫秒循环一次）。
		ap.speed_scale = move_speed / CharAnim.RUN_GROUND_SPEED
		_base_ss[kind] = ap.speed_scale
		_aps[slot] = ap


## 递归设渲染层。glb 实例的 mesh 都挂在子节点上，只设根节点不管用 ——
## 漏一个部件，那块就会在爆炸后被贴花染色。
func _set_render_layer(n: Node, mask: int) -> void:
	if n is VisualInstance3D:
		(n as VisualInstance3D).layers = mask
	for c in n.get_children():
		_set_render_layer(c, mask)


func _find_mesh_instance(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n as MeshInstance3D
	for c in n.get_children():
		var r: MeshInstance3D = _find_mesh_instance(c)
		if r != null:
			return r
	return null


# ---------------- 生命周期 ----------------

## 刷一只普通怪。槽位不够时返回 -1。
func spawn(pos: Vector3, hp: float) -> int:
	return _spawn(pos, hp, KIND_NORMAL)


## 刷一只精英（大象精）。槽位不够时返回 -1。
func spawn_elite(pos: Vector3, hp: float) -> int:
	return _spawn(pos, hp, KIND_ELITE)


func _spawn(pos: Vector3, hp: float, kind: int) -> int:
	var pool: Array = _free_elite if kind == KIND_ELITE else _free_normal
	if pool.is_empty():
		return -1
	var i: int = pool.pop_back()
	var half: float = _h[i] * 0.5
	var rise: float = _h[i] * SPAWN_RISE_RATIO
	_px[i] = pos.x
	# 起始高度必须等于现形公式在 p=0 时的值（见 _physics_process 里的现形分支），
	# 否则刷出来那一帧先出现在地面之上，下一帧又掉进地里再升起来 —— 视觉上就是"闪一下"
	_py[i] = _ground_y(pos.x, pos.z) + half - rise
	_pz[i] = pos.z
	_hp[i] = hp
	_hp_max[i] = hp
	_spawn_t[i] = SPAWN_IN_TIME
	_flash[i] = 0.0
	_kbx[i] = 0.0
	_kbz[i] = 0.0
	# 现形那 0.4 秒还没进移动循环，_walk_f 会是上一只留下的值（可能是 0.22），
	# 动画速度会跟着。这里给满速，等真正开始走再由到达系数接管。
	_walk_f[i] = 1.0
	_bob[i] = randf() * TAU
	_alive[i] = 1
	# 用的是复用池，上一只死时挂的状态必须清干净，否则新刷出来的怪会带着燃烧
	for slot in range(_slot_count):
		var k: int = slot * SLOTS + i
		_st_time[k] = 0.0
		_st_stack[k] = 0
		_st_tick[k] = 0.0
	_active.append(i)
	# ⚠️ 必须立刻同步节点位置：槽位是复用的，节点还停在上一只死掉的地方。
	#    只设 visible 不设位置的话，会先在旧位置闪一帧，再被 _update_render 挪走。
	_nodes[i].position = Vector3(_px[i], _py[i] - half, _pz[i])
	_nodes[i].visible = true
	# 每只从随机相位起跑，否则几百只猪精会整齐划一地同步抬腿
	var ap: AnimationPlayer = _aps[i]
	ap.play("run")
	ap.seek(randf() * _anim_len[kind], true)
	return i


func kill(i: int) -> void:
	if i < 0 or i >= SLOTS or _alive[i] == 0:
		return
	var pos := Vector3(_px[i], _py[i], _pz[i])
	var was_elite: bool = _kind[i] == KIND_ELITE
	_release(i)
	enemy_killed.emit(pos, exp_drop)
	enemy_died.emit(pos, was_elite)
	if was_elite:
		elite_killed.emit(pos)
	if _on_kill_cb.is_valid():
		_on_kill_cb.call(pos, exp_drop)


## 把槽位收回池子并隐藏。kill() 和 clear_all() 共用这一段，
## 区别只在于「要不要发击杀信号 / 要不要掉经验」。
func _release(i: int) -> void:
	_alive[i] = 0
	if _kind[i] == KIND_ELITE:
		_free_elite.append(i)
	else:
		_free_normal.append(i)
	var k := _active.find(i)
	if k >= 0:
		_active.remove_at(k)
	_nodes[i].visible = false
	_aps[i].stop()          # 死了就停动画，省下每帧的骨骼更新


## 进门清场：不留尸体、不掉经验、不算击杀。
## 走 kill() 会让每只怪都掉一颗灵石，进门瞬间地上一片 —— 那是刷经验漏洞，不是清场。
func clear_all() -> void:
	for i in _active.duplicate():
		_release(i)


## 返回是否击杀。现形期内免疫（含 DoT 光环）。
## flash=false 用于持续伤害：燃烧每 0.5s 一跳，闪白会让敌人不停抽搐。
func damage(i: int, amount: float, flash: bool = true) -> bool:
	if i < 0 or i >= SLOTS or _alive[i] == 0:
		return false
	if _spawn_t[i] > 0.0:
		return false
	_hp[i] -= amount
	if flash:
		_flash[i] = 1.0
	if _hp[i] <= 0.0:
		kill(i)
		return true
	return false


func alive_count() -> int:
	return _active.size()


## 当前活着的精英数。刷怪器用它把精英数压在波次表给的 elite_cap 以内。
func elite_alive_count() -> int:
	var n := 0
	for i in _active:
		if _kind[i] == KIND_ELITE:
			n += 1
	return n


func is_valid(i: int) -> bool:
	return i >= 0 and i < SLOTS and _alive[i] == 1 and _spawn_t[i] <= 0.0


func is_elite(i: int) -> bool:
	return _kind[i] == KIND_ELITE


## 剩余血量比例。残血斩杀类的牌用它判断。
func hp_ratio(i: int) -> float:
	if _hp_max[i] <= 0.0:
		return 0.0
	return _hp[i] / _hp_max[i]


## 最大血量。处决精英时按比例扣血要用它。
func hp_max_of(i: int) -> float:
	return _hp_max[i]


## 施加击退。dir 是水平方向（会被归一化），speed 是初速（米/秒）。
## 多个来源叠加，不覆盖 —— 被两把武器同时打中就该飞得更远。
func apply_knockback(i: int, dir: Vector3, speed: float) -> void:
	if i < 0 or i >= SLOTS or _alive[i] == 0 or speed <= 0.0:
		return
	# 现形期免疫：刚刷出来的怪不该被打飞，那会让它直接飞进人堆
	if _spawn_t[i] > 0.0:
		return
	var f: float = speed * (KB_ELITE_RESIST if _kind[i] == KIND_ELITE else 1.0)
	var flat := Vector2(dir.x, dir.z)
	if flat.length_squared() < 1e-6:
		return
	flat = flat.normalized()
	_kbx[i] += flat.x * f
	_kbz[i] += flat.y * f


func position_of(i: int) -> Vector3:
	return Vector3(_px[i], _py[i], _pz[i])


## 瞄准点（头部）。武器瞄准敌人和射线判定都用它 —— 用身体中心会让弹道朝下。
## 伤害飘字、爆炸中心、掉落位置仍然用 position_of()（身体中心看着更自然）。
func aim_position(i: int) -> Vector3:
	# ⚠️ _py 已经是**敌人中心高度**（_py = 地面 + _h * 0.5，见 spawn），
	# 这里再加 _h * 比例就是瞄头顶 —— 之前 AIM_HEAD_RATIO 0.42 / 0.5 都打不中，
	# 因为火球一直从敌人头顶擦过去。
	return Vector3(_px[i], _py[i], _pz[i])


## 敌人当前的速度向量（朝玩家直线追，含减速状态倍率）。
## 火球发射时算提前量用 —— 火球慢，照当前位置射必空。
func velocity_of(i: int) -> Vector3:
	if not is_valid(i):
		return Vector3.ZERO
	if _player == null:
		return Vector3.ZERO
	var dx: float = _player.global_position.x - _px[i]
	var dz: float = _player.global_position.z - _pz[i]
	var d: float = sqrt(dx * dx + dz * dz)
	if d < 0.001:
		return Vector3.ZERO
	var spd: float = move_speed * _speed_factor(i)
	return Vector3(dx / d, 0.0, dz / d) * spd


# ---------------- 状态 API（供 DamageSystem 调用）----------------

## 注册一种状态，返回它的槽位。必须在敌人刷出来之前调用（arena 里在刷怪前 setup）。
func register_status(def: Resource) -> int:
	var slot: int = _slot_count
	_status_defs.append(def)
	_slot_count += 1
	var n: int = _slot_count * SLOTS
	_st_time.resize(n)
	_st_stack.resize(n)
	_st_tick.resize(n)
	return slot


## 叠层 + 刷新持续时间。返回 true 表示"这一次刚好叠满"（已满层再打不会重复触发）。
func apply_status(i: int, slot: int, stacks: int) -> bool:
	if not is_valid(i):
		return false
	var def: Resource = _status_defs[slot]
	var k: int = slot * SLOTS + i
	var was: int = _st_stack[k]
	var mx: int = maxi(1, int(def.max_stacks))
	var now: int = mini(was + stacks, mx)
	_st_stack[k] = now
	_st_time[k] = float(def.duration)
	if _st_tick[k] <= 0.0:
		_st_tick[k] = float(def.tick_interval)
	return now == mx and was < mx


## 清空某个状态（测试 / 净化类效果用）
func clear_status(i: int, slot: int) -> void:
	if i < 0 or i >= SLOTS or slot < 0:
		return
	var k: int = slot * SLOTS + i
	_st_time[k] = 0.0
	_st_stack[k] = 0
	_st_tick[k] = 0.0


func status_stacks(i: int, slot: int) -> int:
	if i < 0 or i >= SLOTS:
		return 0
	if _st_time[slot * SLOTS + i] <= 0.0:
		return 0
	return _st_stack[slot * SLOTS + i]


## 清空层数并返回被消费掉的层数（0 = 本来就没有）
func consume_status(i: int, slot: int) -> int:
	if i < 0 or i >= SLOTS:
		return 0
	var k: int = slot * SLOTS + i
	var n: int = _st_stack[k]
	if n <= 0:
		return 0
	_st_stack[k] = 0
	_st_time[k] = 0.0
	_st_tick[k] = 0.0
	return n


## 所有状态的移速倍率连乘（两种减速叠在一起会更慢）
func _speed_factor(i: int) -> float:
	var f: float = 1.0
	for slot in range(_slot_count):
		var k: int = slot * SLOTS + i
		if _st_time[k] > 0.0:
			f *= float(_status_defs[slot].speed_mult)
	return f


## 靠近玩家的到达系数：远满速 → 贴到 `命中半径 + STOP_PAD` 时只剩 STOP_MIN_RATIO。
## 这是一条平滑斜坡，不是开关 —— 一圈敌人如果都在同一个半径上速度突变，
## 看起来就是集体抽一下。
func _arrive(i: int, d: float) -> float:
	var stop_r: float = _hr[i] + STOP_PAD
	return lerpf(STOP_MIN_RATIO, 1.0, clampf((d - stop_r) / STOP_RAMP, 0.0, 1.0))


## 每帧推进：剩余时间衰减 + 燃烧按 tick 结算。
## ⚠️ 反向遍历 _active：damage() 可能击杀并从 _active 里 remove_at，
##    正序遍历会跳过元素。倒序遍历时被删掉的下标都在当前位置之后，索引仍然有效。
func _tick_statuses(delta: float) -> void:
	if _slot_count == 0:
		return
	for slot in range(_slot_count):
		var def: Resource = _status_defs[slot]
		var base: int = slot * SLOTS
		var dps: float = float(def.damage_per_sec)
		var iv: float = maxf(0.05, float(def.tick_interval))
		for n in range(_active.size() - 1, -1, -1):
			var i: int = _active[n]
			var k: int = base + i
			if _st_time[k] <= 0.0:
				continue
			_st_time[k] -= delta
			if _st_time[k] <= 0.0:
				_st_time[k] = 0.0
				_st_stack[k] = 0
				_st_tick[k] = 0.0
				continue
			if dps <= 0.0:
				continue
			_st_tick[k] -= delta
			if _st_tick[k] <= 0.0:
				_st_tick[k] = iv
				# 持续伤害不闪白（否则燃烧的敌人会一直抽搐），也不走 DamageSystem 的 on_hit
				damage(i, dps * iv * float(_st_stack[k]), false)


# ---------------- 查询 API ----------------

## 最近的敌人（不限方向）。没有就返回 -1。
## 自动攻击用：不依赖视角，只按距离选。
func nearest(origin: Vector3, max_dist: float) -> int:
	var best := -1
	var best_d := max_dist * max_dist
	for i in _active:
		if not is_valid(i):
			continue
		var dx := _px[i] - origin.x
		var dy := _py[i] - origin.y
		var dz := _pz[i] - origin.z
		var d2 := dx * dx + dy * dy + dz * dz
		if d2 < best_d:
			best_d = d2
			best = i
	return best


## 按距离升序取前 limit 个候选。给"视线被挡就换下一个"用。
## 返回的 Array 是敌人下标，近的在前。
func nearest_list(origin: Vector3, max_dist: float, limit: int, out: Array) -> void:
	out.clear()
	var tmp: Array = []
	var md2 := max_dist * max_dist
	for i in _active:
		if not is_valid(i):
			continue
		var dx := _px[i] - origin.x
		var dy := _py[i] - origin.y
		var dz := _pz[i] - origin.z
		var d2 := dx * dx + dy * dy + dz * dz
		if d2 <= md2:
			tmp.append({"idx": i, "d2": d2})
	tmp.sort_custom(func(a2, b2): return a2["d2"] < b2["d2"])
	for k in mini(limit, tmp.size()):
		out.append(int(tmp[k]["idx"]))


## 球体重叠查询（AoE / 护体罡气 / 火球飞行碰撞）。判定球心一律取腰部。
func sphere_overlaps(center: Vector3, radius: float, out: Array) -> void:
	out.clear()
	var r2 := radius * radius
	for i in _active:
		if not is_valid(i):
			continue
		var dx := _px[i] - center.x
		var dy := _py[i] - center.y
		var dz := _pz[i] - center.z
		if dx * dx + dy * dy + dz * dz <= r2:
			out.append(i)


## 背后扇区查询（HUD 屏幕边缘方向箭头用）：min_ang_deg 之外、按距离升序、最多 limit_n 个
func behind_query(origin: Vector3, fwd: Vector3, min_ang_deg: float, max_dist: float, limit_n: int, out: Array) -> void:
	out.clear()
	var cos_limit := cos(deg_to_rad(min_ang_deg))
	for i in _active:
		if not is_valid(i):
			continue
		var dx := _px[i] - origin.x
		var dz := _pz[i] - origin.z
		var d := sqrt(dx * dx + dz * dz)
		if d > max_dist or d < 0.001:
			continue
		var c := (dx * fwd.x + dz * fwd.z) / d
		if c > cos_limit:
			continue
		out.append({"idx": i, "dist": d})
	out.sort_custom(func(a, b): return a["dist"] < b["dist"])
	if out.size() > limit_n:
		out.resize(limit_n)


## 视野内可见数（刷怪器第二套节流）
func count_visible(cam_pos: Vector3, fwd: Vector3, half_fov_cos: float, max_dist: float) -> int:
	var n := 0
	for i in _active:
		if not is_valid(i):
			continue
		var dx := _px[i] - cam_pos.x
		var dy := _py[i] - cam_pos.y
		var dz := _pz[i] - cam_pos.z
		var d := sqrt(dx * dx + dy * dy + dz * dz)
		if d > max_dist or d < 0.001:
			continue
		if (dx * fwd.x + dy * fwd.y + dz * fwd.z) / d >= half_fov_cos:
			n += 1
	return n


# ---------------- 每帧更新 ----------------

func _physics_process(delta: float) -> void:
	if _player == null:
		return
	var ppx := _player.global_position.x
	var ppz := _player.global_position.z

	# 状态先结算：燃烧可能打死人、减速要在本帧移动里生效，且必须跑在建网格之前
	_tick_statuses(delta)

	_grid.clear()
	for i in _active:
		_grid.insert(i, _px[i], _pz[i])

	for i in _active:
		if _spawn_t[i] > 0.0:
			_spawn_t[i] -= delta
			continue
		if _flash[i] > 0.0:
			_flash[i] = maxf(0.0, _flash[i] - delta * 12.0)
			# 闪白只在这 0.125 s 里写材质，归零那一帧写回 0 之后就不再碰了。
			# 以前放在 _update_render 里每次刷 240 只，哪怕 flash 恒为 0 —— 纯浪费。
			var m: ShaderMaterial = _mats[i]
			if m != null:
				m.set_shader_parameter("flash", _flash[i])
		if frozen:
			continue
		var dx := ppx - _px[i]
		var dz := ppz - _pz[i]
		var d := sqrt(dx * dx + dz * dz)
		if d > 0.001:
			# 移速乘状态倍率（减速词条 / 状态），再乘「靠近玩家的到达系数」
			var f: float = _speed_factor(i) * _arrive(i, d)
			_walk_f[i] = f
			var spd: float = move_speed * f
			_px[i] += (dx / d) * spd * delta
			_pz[i] += (dz / d) * spd * delta
		# 击退：叠加在追击之上，指数衰减。放在分离之前，让分离还能把撞在一起的人推开
		if _kbx[i] != 0.0 or _kbz[i] != 0.0:
			_px[i] += _kbx[i] * delta
			_pz[i] += _kbz[i] * delta
			var damp: float = exp(-KB_DAMPING * delta)
			_kbx[i] *= damp
			_kbz[i] *= damp
			if absf(_kbx[i]) < 0.02 and absf(_kbz[i]) < 0.02:
				_kbx[i] = 0.0
				_kbz[i] = 0.0
		_bob[i] += delta * 6.0

	# ---- 分离：位置修正，每帧一次 ----
	# 修正量直接取自「重叠深度」，不是施加力：推出去的距离永远小于重叠本身，
	# 所以不可能过冲，也就不存在"推过头→再推回来"的抖动。
	# **边算边改**（后面的人看到的是前面的人已经让开的位置），比"全部算完再一起改"
	# 收敛快，而且省掉一整组缓存列 —— 修正本来就该和查询在同一帧发生，
	# 缓存 16 帧再连续施加 16 次，位移会变成重叠的 16 倍，反而炸开。
	# 封顶 = 2 帧步长。必须比追击快一倍 —— 追击是 1 步/帧，分离只给到 1.0~1.2 步时
	# 顶得住，但**挤散了之后没有余力撑回来**：实测封顶 1.2 步时队形一路塌到
	# 最近邻 0.78 m，重叠 270 对。2 步是"能撑回去"的最低值。
	var max_step: float = move_speed * delta * 2.0
	for i in _active:
		if _spawn_t[i] > 0.0:
			continue
		_grid.query(_px[i], _pz[i], _nbr)
		var ix: float = _px[i]
		var iz: float = _pz[i]
		var sx := 0.0
		var sz := 0.0
		for j in _nbr:
			if j == i or _spawn_t[j] > 0.0:
				continue
			var dx := ix - _px[j]
			var dz := iz - _pz[j]
			var d2 := dx * dx + dz * dz
			# 过滤半径必须是**两只半径之和** —— 那才是"重叠深度归零"的距离。
			# 以前写成 max(sep_i, sep_j)，只有半径的一半：距离一过那里就 continue，
			# 但推力仍按 (sep_i + sep_j) - d 算，于是推力在那个半径上**从满值直接掉到 0**。
			# 敌人被推到那里→推力归零→被追击拉回来→又挨一记满推力，每帧一次极限环。
			var reach: float = _sep[i] + _sep[j]
			if d2 > reach * reach or d2 < 1e-8:
				continue
			var d := sqrt(d2)
			var w := reach - d
			sx += (dx / d) * w
			sz += (dz / d) * w
		sx *= SEPARATION_RATE * delta
		sz *= SEPARATION_RATE * delta
		var l2: float = sx * sx + sz * sz
		if l2 > max_step * max_step:
			var k: float = max_step / sqrt(l2)
			sx *= k
			sz *= k
		_px[i] = ix + sx
		_pz[i] = iz + sz

	# 边界以地图中心为圆心（MapBounds），不是原点
	for i in _active:
		var c := MapBounds.clamp_xz(_px[i], _pz[i])
		_px[i] = c.x
		_pz[i] = c.y

	# 高度必须等**所有水平位移都结算完**再算。
	# 互推和边界限制都会改 _px/_pz，提前算出来的 _py 对应的是旧位置 ——
	# 在 41° 的坡上这一点偏差就能让脚和地面差出 0.1 m（实测 -0.057 ~ +0.104）。
	for i in _active:
		var half: float = _h[i] * 0.5
		if _spawn_t[i] > 0.0:
			var p := 1.0 - clampf(_spawn_t[i] / SPAWN_IN_TIME, 0.0, 1.0)
			_py[i] = _ground_y(_px[i], _pz[i]) + half - _h[i] * SPAWN_RISE_RATIO * (1.0 - p)
		else:
			# 颠簸只向上：模型原点在脚底，向下沉会穿进地面
			_py[i] = _ground_y(_px[i], _pz[i]) + half + (sin(_bob[i]) * 0.5 + 0.5) * BOB_UP

	for i in _active:
		if _spawn_t[i] > 0.0:
			continue
		var dx := _px[i] - ppx
		var dz := _pz[i] - ppz
		var cr: float = _hr[i] + CONTACT_PAD
		if dx * dx + dz * dz < cr * cr:
			if _player.has_method("take_damage"):
				_player.take_damage(contact_damage)
			break

	_update_render()


## 把 SoA 数据写进节点：位置（脚底对齐）、朝向玩家、现形缩放。
## ⚠️ visible 不在这里维护 —— _spawn() 置 true、kill() 置 false，两处已经闭环。
##    以前这里每帧对全部 252 个槽位写一遍 visible，是纯浪费。
func _update_render() -> void:
	var ppx := _player.global_position.x
	var ppz := _player.global_position.z
	for i in _active:
		var n: Node3D = _nodes[i]
		# 模型原点在脚底 -> 节点 y = 身体中心 - 半身高
		var half: float = _h[i] * 0.5
		n.position = Vector3(_px[i], _py[i] - half, _pz[i])
		# 面向玩家：绕 Y 旋转 θ 后，模型的 +Z 面朝向 (sinθ, 0, cosθ)。
		# 令其等于指向玩家的 (dx, dz)，得 θ = atan2(dx, dz)。
		# 实测猪精正面是 +Z（不是 Godot 惯例的 -Z），所以第一版写成 atan2(-dx,-dz) 时全部背对玩家。
		var dx := ppx - _px[i]
		var dz := ppz - _pz[i]
		n.rotation.y = atan2(dx, dz)
		# 跑步动画的播放速度跟着实际移速走 —— 贴到玩家身边只剩 22% 速度的人
		# 不能还保持满速踏腿。只在变化超过 0.02 时才写，省掉每帧 240 次属性赋值。
		var want: float = _base_ss[_kind[i]] * _walk_f[i]
		if absf(want - _ss[i]) > 0.02:
			_ss[i] = want
			var ap: AnimationPlayer = _aps[i]
			ap.speed_scale = want
		var s: float = BODY_SCALE[_kind[i]]
		if _spawn_t[i] > 0.0:
			s *= 0.6 + 0.4 * (1.0 - clampf(_spawn_t[i] / SPAWN_IN_TIME, 0.0, 1.0))
		n.scale = Vector3(s, s, s)
