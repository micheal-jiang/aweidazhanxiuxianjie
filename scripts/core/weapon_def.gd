class_name WeaponDef
extends Resource
## 一把武器的全部静态数据。放 res://config/weapons/*.tres。
##
## 新加一把武器 = 丢一个 .tres 进去 + 挑一个行为场景。
## **不改任何代码**，除非它的行为不属于现有 6 类。
##
## 行为场景（scenes/weapons/）：
##   projectile  投射物：直射 / 齐射 / 穿透 / 弹射 / 追踪 / 回旋 / 投掷 / 爆炸
##   melee       近战：扇形 / 全周 / 双向 / 锁敌突刺
##   aura        光环：以自身为中心按 tick 结算
##   orbit       环绕：若干实体绕着玩家转
##   deploy      布置：地雷 / 落地滞留 / 移动轨迹
##   beam        连线：拴住目标持续伤害 / 锥形持续

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var desc: String = ""

## 行为脚本所在的场景。30 把武器共用 6 个场景，靠下面的参数区分。
@export var behavior_scene: PackedScene = null

@export_group("基础数值")
## 单次命中的基础伤害。等级不会自动加它 —— 成长全靠词条掷骰。
@export var damage: float = 10.0
## 攻击间隔（秒）。实际间隔 = 这个值 ÷ 角色攻速倍率
@export var cooldown: float = 0.8
## 单次发射几个（投射物数 / 光环层数 / 环绕个数 / 同时布设数）
@export var projectile_count: int = 1
## 武器自带暴击加成，叠到角色暴击率上
@export_range(0.0, 1.0, 0.01) var crit_bonus: float = 0.0
## 武器自带击退基值（倍数制，1.0 = 标准）
@export var knockback: float = 1.0

@export_group("射程与弹道")
## 弹速（米/秒）。近战类忽略
@export var speed: float = 22.0
## 最大射程（米）。近战/光环类当作作用半径
@export var max_range: float = 22.0
## 穿透几个目标（1 = 只打一个）
@export var pierce: int = 1
## 命中后弹射几次（0 = 不弹）
@export var bounce: int = 0
## 齐射扇形角（度）。0 = 全部叠在一条线上
@export_range(0.0, 180.0, 1.0) var spread_deg: float = 0.0
## 追踪强度：0 = 直线，1 = 每帧朝目标转向
@export_range(0.0, 1.0, 0.01) var homing: float = 0.0
## 回旋：飞到尽头后返回，回程再算一次命中
@export var boomerang: bool = false

@export_group("范围")
## 命中点爆炸半径（0 = 不爆炸）
@export var blast_radius: float = 0.0
## 光环 / 环绕 / 布置 的作用半径
@export var radius: float = 3.0
## 持续型（光环 tick 间隔 / 布置物存在时长 / 灼烧区时长）
@export var tick_interval: float = 0.5
@export var lifetime: float = 0.0

@export_group("成长")
## 武器总等级上限。对标 Megabonk Firestaff 的 8 级 ——
## 每拿到一张词条卡 +1 级，8 级封顶。
@export_range(1, 40) var max_level: int = 8

## 词条表。每条词条有自己的等级上限，抽卡时作为独立卡牌出现在池子里。
## 用 sub_resource 内联写在本武器 .tres 里，不单独建文件。
@export var upgrades: Array[WeaponUpgrade] = []

## 元素。**只影响染色，不影响行为** —— 六种行为类共用同一套弹体和爆炸预制体，
## 靠颜色区分火/冰/雷/毒。以后真做了分元素预制体，改 VFX._family() 一处即可。
@export_enum("fire", "ice", "lightning", "poison", "neutral") var element: String = "fire"

const ELEM_ORDER: Array = ["fire", "ice", "lightning", "poison", "neutral"]

func element_index() -> int:
	var i: int = ELEM_ORDER.find(element)
	return i if i >= 0 else 0
