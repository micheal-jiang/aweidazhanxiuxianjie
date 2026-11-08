extends Node3D
## MVP 竞技场总装：把场景里挂好的各系统串成最小闭环。
##
## ⚠️ 本脚本**不创建任何节点**。
## 所有节点都挂在 res://scenes/levels/arena.tscn 里，编辑器里能直接看到、
## 参数也能直接在检查器里改。这里只做三件事：
##     1. 取节点引用   2. 依赖注入   3. 连信号
##
## 闭环链路：
##   移动/闪现 -> 刷怪器按时间轴投放 -> 御剑命中 -> 敌人死亡
##   -> 掉落灵石 -> 吸取 -> 经验 -> 升级 -> 3 选 1 词条 -> 属性变强 -> 循环
##   -> 血量归零 -> 结算面板 -> R 重开

@onready var player: Node3D = $Player
@onready var progression: Node = $Progression
@onready var mgr: Node3D = $EnemyManager
@onready var terrain: Node = $TerraBrush
@onready var damage_sys: Node = $DamageSystem
@onready var popup: CanvasLayer = $DamagePopup
@onready var scar: Node3D = $TerrainScar
@onready var skill: Node = $SkillSystem
@onready var pickups: Node3D = $PickupManager
@onready var director: Node = $SpawnDirector
@onready var weapon: Node = $WeaponSystem
@onready var vfx: Node3D = $VFX
@onready var game_director: Node = $GameDirector
@onready var hud: CanvasLayer = $HUD
@onready var upgrade_ui: CanvasLayer = $UpgradeUI
@onready var result_ui: CanvasLayer = $ResultUI


func _ready() -> void:
	_wire()
	game_director.start_match()


## 依赖注入 + 信号连接。
## 顺序敏感：Progression 必须先建好（它在场景里位于最前），其余系统依赖它。
func _wire() -> void:
	# 玩家：需要知道敌人管理器（罗盘）和 Progression（血量真相源）
	player.bind_enemies(mgr)
	# ⚠️ 这一行以前漏掉了 —— 少了它，玩家受伤不走 Progression，
	#    died 信号永远不触发，结算面板永远出不来。
	player.bind_progression(progression)

	# 敌人：需要追谁、以及脚下的地形（有起伏后高度必须每帧采样）
	mgr.set_player(player)
	mgr.set_terrain(terrain)

	# 伤害总闸：状态槽必须建在"敌人刷出来"之前，所以放在这里而不是更后面
	popup.setup(player.camera)
	damage_sys.setup(mgr, progression, player, popup)
	scar.set_terrain(terrain)

	# 灵石：敌人死亡掉落直连
	pickups.setup(player, progression)
	mgr.enemy_killed.connect(pickups.drop_exp)

	# 刷怪器：往哪刷、刷给谁
	director.setup(player, mgr)

	# 武器：需要相机（瞄准）、敌人（命中）、Progression（伤害/攻速等词条）、
	#       DamageSystem（唯一伤害入口）、TerrainScar（沿途犁地）
	weapon.setup(player, player.camera, mgr, progression, damage_sys, scar, vfx)
	player.weapon = weapon

	# 神通：只管冷却和按键，实际弹道复用 weapon.cast_volley()
	skill.setup(progression, weapon)

	# 总控：状态机 + 波次时间轴
	game_director.setup(player, mgr, pickups, director, progression)

	# UI
	hud.setup(progression, player, skill)

	upgrade_ui.setup(progression)
	upgrade_ui.picked.connect(_on_upgrade_picked)
	game_director.upgrade_offered.connect(func(choices): upgrade_ui.show_ui(choices))

	result_ui.setup(progression)
	game_director.died.connect(func(_s): result_ui.show_result(_s))


func _on_upgrade_picked(idx: int) -> void:
	game_director.confirm_upgrade(idx, upgrade_ui.get_choices())


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		var p := get_tree().paused
		get_tree().paused = not p
	if event.is_action_pressed("build_ui"):
		print("perks: ", progression._perks)
