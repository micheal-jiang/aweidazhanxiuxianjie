# 修仙幸存者 — 项目长期约定

## 用户明确的工程习惯（必须遵守）

### 1. 逻辑只要一条，禁止兜底分支（最重要）

**用户原话**：「逻辑就只要一条，不要做这种兜底逻辑。尤其是我让你修改，
不要保留原逻辑，这样子后面不知道走了哪条逻辑，很难测试和定位。」

三条具体要求：

1. **单一路径**：任何功能只保留一条执行路径，不要写
   「优先 A → 失败退回 B」这种兜底/降级分支。
2. **修改即替换**：让我改某个逻辑时，**把原逻辑删掉**，不是"新增一条 + 保留旧的"。
   新旧并存 = 不知道哪条在生效 = 无法测试和定位。
3. **失败就暴露**：取不到、找不到、条件不满足时直接报错/警告返回，
   不要静默补一个默认值或备用方案把问题盖住。

**反例（已发生并被纠正）**：
```gdscript
# ❌ 双路 fallback
_model_root = get_node_or_null("ModelRoot")
if _model_root == null:
    _model_root = load(model_path).instantiate()   # 兜底
```

**正解**：
```gdscript
# ✅ 单路 + 暴露问题
_model_root = get_node_or_null("ModelRoot") as Node3D
if _model_root == null:
    push_warning("[Player] 场景里找不到 ModelRoot -> 无可见角色")
    return
```

**推论**：代码只做「场景里做不了、或换资源后需要重算」的事
（例如按包围盒自动缩放、落地对齐），不负责创建资源本身。
同理，无意义的中转/包装层也不要留（见下条 player_attach.gd）。

### 1b. 禁止 `set_script()` 运行时挂载 & 禁止 `*_scene.gd` 中转层

2026-11-01 已全量整改（用户要求「这种情况全部改掉」）。

**整改前**：arena.gd 用 `node.set_script(load(...))` 把 9 个系统脚本塞到空 Node 上，
场景里看不到；还有 `arena_scene.gd` / `stress_cpu_scene.gd` / `player_attach.gd`
三个「只有一行 extends」的中转脚本，导致编辑器里点节点找不到真正的控制器。

**整改后**：
- `scenes/levels/arena.tscn` 含全部节点，脚本直接挂在各节点上，
  参数（arena_radius / enemy_hp / total_cap / wave_* / match_duration / assist_angle）
  直接写在节点属性里，检查器可改
- `arena.gd` 只剩 `@onready` 取引用 + 依赖注入 + 连信号 + `start_match()`
- 三个中转脚本全部删除，场景直接指向真实脚本

**现在的场景结构**：
```
arena (Node3D) -> arena.gd
├─ WorldEnvironment / Sun / Ground / GroundBody
├─ Progression      -> core/progression.gd
├─ Player           -> instance of player.tscn
├─ EnemyManager     -> core/enemy_manager.gd
├─ PickupManager    -> core/pickup_manager.gd
├─ SpawnDirector    -> core/spawn_director.gd
├─ WeaponSystem     -> combat/weapon_system.gd   ← 现在是 arena 子节点，不再是 player 子节点
├─ GameDirector     -> core/game_director.gd
└─ HUD / UpgradeUI / ResultUI -> ui/*.gd
```
`scenes/levels/stress_cpu.tscn` 同样处理（Camera3D/Ground/Sun/Target/EnemyManager 进场景）。

**生成手法**：手写 .tscn 容易出错，改用一次性 `extends SceneTree` 脚本
构建节点树 → `PackedScene.pack(root)` → `ResourceSaver.save()`，让 Godot 自己写语法。
- ⚠️ 保存前要给子节点设 `owner = root`，但**不要递归进实例节点**（如 Player），
  否则实例会被拍平展开而不是保存成 `instance=ExtResource(...)`
- ⚠️ 脱离场景树时 `look_at()` 会报 "Node not inside tree"，
  必须用 `look_at_from_position(pos, target, up)`
- ⚠️ `ResourceSaver.save()` 不会写 `[gd_scene]` 的 uid，需事后手动补回

### 2. 测试由用户自己做

不要代替用户跑游戏做玩法测试。可以做的是：
- 静态检查 `--headless --check-only --script`
- 无头冒烟 `--headless --quit-after 200`（⚠️ 静态检查抓不到 shader 编译错误，必须实跑一次）

### 3. 不做过度设计

最小闭环优先。技术方案要考量但要适度。

---

## 项目结构现状

- 引擎 Godot **4.7.1.stable**，PC 端，渲染器 **Forward+**
- 视角：**第三人称过肩**（原为第一人称，2026-10-31 改）
- 不用 Git（用户明确要求）
- 人物模型：`res://模型资源/人物/主角 (1).glb`
  挂于 `scenes/player/player.tscn` 的 `ModelRoot` 节点
  ⚠️ 该 glb **不带 AnimationPlayer**（无自带动画），目前静止站姿
- 大部分系统仍是 `_ready()` 里代码创建（arena / 敌人 / UI），
  但**可见资产一律进场景**
- **`player.gd` 直接挂在 `player.tscn` 的根节点上**（CharacterBody3D）。
  2026-11-01 删掉了中间层 `player_attach.gd`（全文只有一行 `extends player.gd`）——
  这层中转导致用户在编辑器里点 player 节点只看到一个一行脚本，找不到真正的控制器。
  **教训：不要留无内容的中转/包装层，和"逻辑只要一条"是同一个原则。**

## GDScript 高危坑（反复踩过）

1. **`Dictionary.get()` 缺键返回 Nil，赋给静态类型变量会当场报错**
   后面的 `if x == null` 根本执行不到。
   → 先 `has()` 判存，或给同类型默认值 `get(k, [])`。
2. **注入引用（静态类型 `Node`/`Node3D`）调用动态脚本方法，不能用 `:=`**
   → 必须显式标注：`var to: Vector3 = (_mgr.position_of(t) - o).normalized()`
3. **返回 `Error` 的内置方法也不能用 `:=`**
   → `var err: int = img.load_from_file(path)`
4. **autoload 标识符在 `--check-only` 时不可见**
   → 本项目已改为依赖注入，只保留 `MotionComfort` 一个 autoload
5. **给基类 `Node` 赋不存在的属性，静态检查抓不到**，运行到才报错
   → 改注入引用的属性/方法前，先手动核对目标脚本是否真有
