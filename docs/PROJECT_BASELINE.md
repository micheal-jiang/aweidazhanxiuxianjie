# 修仙幸存者 · 项目定案基线（唯一事实源）

> **状态**：本文档为项目**唯一事实源（Single Source of Truth）**。
> 任何人（含主理人、各专家）在产出方案、代码、配置前，**必须以此文档为准**。
> 若其他文档（`gameplay-design.md` / `3d_fps_tech_constraints*.md`）与本文档冲突，**以本文档为准**，并回头修正源文档。
>
> 建立原因：本轮协作出现两次版本错配（专家评审的是过期版本；数值被旧数据覆盖），浪费两轮往返。
>
> 最后更新：2026-10-31 ｜ 引擎 Godot v4.7.1.stable

---

## 一、项目基线

| 项 | 值 |
|---|---|
| 项目名 | 修仙幸存者 |
| 工程路径 | `D:/workbuddygodotworkspace/第一个幸存者项目/` |
| 引擎 | Godot **v4.7.1.stable** |
| 平台 | **PC（键鼠为主，手柄可选）**，不做移动端 |
| 视角 | **3D 第一人称（FPS）** |
| 渲染器 | **`forward_plus`**（已切换并验证生效，Vulkan 1.4.325） |
| 类型 | 单局制割草 Roguelite + 修仙境界包装 + 轻度局外元进度 |
| MCP 连接器 | **`godot-mcp-xingcunzhe`（9088）** ← 本项目唯一正确连接器 |

⚠️ **另一个 `godot-mcp` 连接器指向 `C:/Users/Administrator/Documents/互动影游引擎`，是另一个工程，禁止在本项目中使用。**

---

## 二、🔒 已冻结数值（不得再变更）

### 2.1 相机与防眩晕

```
垂直 FOV 滑条       : 60 – 100 连续可调
FOV 默认            : 75°          【已冻结，终止 72/75 争议】
FOV 预设档位        : 70 / 75(默认) / 82 / 88
动态 FOV 脉冲上限   : 瞬时 ≤ 88°，变化速率 ≤ 25°/s
冲刺 FOV 增量       : +6°  (1.0 s 回弹)
受击 FOV            : −2°  (0.15 s 回弹)
Head Bob           : 默认关闭 (0)，设置项 0 / 50% / 100%
Camera Roll        : 恒为 0（禁用）
受击镜头            : 「绝不旋转镜头」→ 改为屏幕边缘红渐变 + FOV −2° + 手柄震动
镜头晃动上限       : 0.35° 旋转 + 0.02 m 位移，0.25 s 衰减
镜头晃动频率       : ≤ 7 Hz（绝对上限 10 Hz）
后坐力              : 视觉后坐与弹道分离，准星上抬 ≤1.5°/发，0.12~0.20 s 回中，累积 ≤4°
屏幕闪白            : 亮度增量 ≤0.35，时长 ≤0.10 s，闪烁 ≤3 Hz，避开 15–25 Hz
「减少眩晕」一键开关: 强制锁 FOV 75° + 关所有镜头晃动 + 关动态模糊 + 关 hitstop
```

**统一实现约定**：所有相机效果读 `MotionComfort` 单例的强度系数（0/1），**禁止在各处散写 if-else**。

### 2.2 玩家

| 项 | 值 |
|---|---|
| 最大生命 | 100（+4/级），不做护盾 |
| 真元 | 100，回复 8/s，击杀回 3；神通消耗 15–40 |
| 移速 | 走 **6.0** / 冲刺 **9.0** / 蹲行 2.5 m/s（无限冲刺） |
| 跳跃 | 初速 6.8 m/s，跳高 1.15 m；重力上 −20 / 下 −28 |
| 闪现 | 距离 8 m，CD 3.5 s，**0.20 s ease-out 插值**，位移与相机**同一条曲线**，无敌 0.4 s |
| 御剑飞行 | 14–18 m/s，**仅赶路/静默期，不进战斗**，MVP 不做 |
| 主攻击 | 14 × 2 发/s；暴击 5% / 150% |
| 拾取范围 | 3.5 m |
| 受击无敌帧 | 0.6 s |

### 2.3 敌人

成长曲线（归一化 `r = t/T`，T = 本档局长）：
```
HP_mult  : 引气 (1+1.10·r)^1.30  → 峰值 ×2.62
		   金丹 (1+1.275·r)^1.35 → 峰值 ×3.03
		   元婴 (1+1.60·r)^1.40  → 峰值 ×3.81
DMG_mult : 1 + C·r   (C = 0.4 / 0.6 / 0.8)  → 峰值 ×1.4 / ×1.6 / ×1.8
```
伤害慢于血量 → 玩家越来越"肉"。

| 类型 | HP | 伤害 | 移速 | 经验/灵石 | 权重 |
|---|---|---|---|---|---|
| 邪祟·小鬼 | 20 | 6 | 4.5 m/s | 2 / 1 | 70% |
| 邪祟·弓手 | 24 | 8(弹体) | 3.0 m/s | 4 / 1 | 20% |
| 邪祟·鬼将（精英） | 320 | 22 | 5.0（冲刺9） | 30 / 8 | 8% |
| 心魔·一相（小 Boss @8:00） | 2,800（固定） | 35 | 4.0 | 120 / 60 | 定时 |
| 心魔·本相（终 Boss @14:00） | 9,000（固定） | 35 | 4.0 | 200 / 100 | 定时 |

### 2.4 同屏规模（北极星指标 = 视野内可见数）

| 指标 | MVP | 正式版 |
|---|---|---|
| **同屏总数** | **120** | **220** |
| **视野内可见数** | **≤80** | **≤80** |
| 精英/Boss 同屏 | ≤8（硬） | ≤8（硬），超出降级为小鬼 |

> **体验主指标是「视野内可见数」而非「同屏总数」**。判据：80 只 × 28% ≈ 22 只可见 =《Killing Floor》打僵尸密度，不是《Vampire Survivors》割草密度。正式版视野内目标 40–70。

### 2.5 战斗

| 项 | 定案 |
|---|---|
| **命中判定** | **全走 `EnemyManager` 自研解析 API**（射线 vs 球 / 球 vs 球），**不用物理射线**（敌人无碰撞体，打不到） |
| 主攻击模式 | 手动御剑（hitscan 式解析射线）+ 自动锁定**辅助** |
| 软锁定 | 搜索锥 = 偏转上限 = 档位角：关 / 弱 6° / 中 12° / 强 15° |
| 判定半径 | **0.35 m**（手感旋钮 0.2–0.6 可调） |
| 法宝自动攻击 | 飞剑/罡气按自身 CD 自动触发，走自研网格选最近 N 个 |
| 顿帧 hitstop | `Engine.time_scale = 0.05`，40–60 ms；恢复必须 `create_timer(t, true, false, true)`；仅击杀/重击/暴击，CD ≥0.5 s，1 s 内累计 ≤120 ms |
| 视角输入 | 写在 `_input()`（不受 time_scale 影响）→ 顿帧期间视角仍跟手 |
| 游戏计时 | 全部用 `Time.get_ticks_msec()` 绝对时间戳，**禁止 delta 累加、禁止 `await create_timer()` 做 CD** |

### 2.6 刷怪与视野

| 项 | 定案 |
|---|---|
| 生成扇区 | 玩家前方 **±100°**（共 200°），距离 **22–35 m** |
| 边界处理 | 越界则**重新采样**（最多 4 次），失败则缩短距离；**禁止直接 clamp**（会破坏角度分布） |
| 站定惩罚 | 水平速度 <0.5 m/s 累计，>1.5 s 激活；背后生成概率：常态 **0%**，激活后 **33%**（前:后 ≈ 2:1） |
| 现形表现 | **0.4 s 三段式**：预警 0–0.25 s（贴地气旋 quad 放大）→ 浮现 0.25–0.40 s（y −0.9→0）→ 参战 |
| 现形期状态 | **`is_spawning=true`**：不可被击中、不造成伤害、**对护体罡气 DoT 也免疫**、不参与分离、不显示在罗盘 |
| 视野内饱和 | 视野内 ≥80 时，优先往背后扇区投放 |
| 呼吸感 | 波次间插入 **4–6 s 静默期** |

### 2.7 三档局长

| 档 | T | 定位 | Boss | 预期终局等级 |
|---|---|---|---|---|
| **引气局** | 5 min | 快速/新手局 | 1 场 @4:30（1,200 HP） | Lv12–16 |
| **金丹局** | 15 min | 标准/完整体验 | 2 场 @8:00（2,800）/ @14:00（9,000） | Lv28–33 |
| **元婴局** | 30 min | 硬核/深度构筑 | 3 场 @13:30（3,200）/ @22:00（8,500）/ @28:30（20,000）+ **渡劫阶段 27:30–30:00** | Lv45–55 |

**解锁**（取先满足者）：引气局默认解锁；金丹局 = 道行 Lv3 或 引气局通关 1 次；元婴局 = 道行 Lv6 或 金丹局通关 1 次。
**新手误入长局**：**不加引导**（用户拍板）。

**渡劫阶段（元婴局 27:30–30:00）**：**独立渡劫机制** —— 全场持续天雷 + 无小怪，只有终 Boss 与走位考验，提供仪式感收尾。

**中途退出结算**：给**部分**元进度（按存活时长 50%），避免"打了 20 分钟白打"；**首次通关加成只给完整通关**。

### 2.8 境界与成长

7 层境界，**「等级 或 时间，取先满足者」**（时间作保底）：

| 境界 | 引气(5) | 金丹(15) | 元婴(30) |
|---|---|---|---|
| 练气 | Lv1/0:00 | Lv1/0:00 | Lv1/0:00 |
| 筑基 | Lv3/0:50 | Lv5/1:20 | Lv6/2:30 |
| 金丹 | Lv6/1:50 | Lv11/3:45 | Lv14/7:00 |
| 元婴 | Lv9/2:50 | Lv18/7:00 | Lv23/13:00 |
| 化神 | Lv11/3:40 | Lv24/10:15 | Lv31/18:30 |
| 炼虚 | Lv13/4:20 | Lv29/12:45 | Lv39/24:00 |
| 大乘 | Lv14/4:50 | Lv32/14:15 | Lv46/27:30 |
| 渡劫 | — | — | 27:30–30:00 |

经验曲线**三档共用一条**：`EXP(N) = round(15 + 6 × N^1.35)`。
**唯一调参旋钮 = 小鬼经验值（默认 2）**，实测不达标就调它，不要动曲线。

**Build 系统**：1 功法 + 3 神通（Q/E/F）+ 无限词条（同名叠 5 层，软上限 12–15）。
MVP 只填 12 个词条，**但架构必须支持 40+**（元婴局玩家要拿 48 个）。

**四杠杆接力**：①血量（前期主）→ ②密度（中期主，13:30 封顶 80）→ ③精英占比（后期主）→ ④机制/词缀/劫云（后期主）。

**杂兵词缀**（r>0.67 后）：护罡 / 自爆 / 疾影 / 分裂 / 聚罡 / **反震**（反震专门克制反伤流贴脸，防一个流派通吃）。

**劫云事件**：雷劫（每 90s）/ 罡风缩圈（每 3min）/ 灵潮（每 4min）/ 心魔幻境（25:00 后每 5min）。

**元进度铁律**：**只给"宽度"不给"高度"**。可解锁更长局长/新功法/新初始词条；属性加成封顶 = 生命 ≤+15% / 移速 ≤+10% / 伤害 ≤+8%。**禁止**大幅数值碾压、局内资源加成、跳过境界。

### 2.8.1 护体罡气：被动 + 主动双层（⚠️ 两者都要实现）

背后威胁方案依赖罡气**常驻被动**生效，但 Input Map 里 `skill_3(F)` 是主动技能。二者不冲突，**必须同时实现**：

| 层 | 形式 | 效果 |
|---|---|---|
| **被动层** | 词条「护体罡气」Lv1–5（常驻） | 背后范围内 **4 Hz** DoT + 轻击退，随等级成长。Lv1 2/tick · Lv3 6/tick · Lv5 15/tick（按 4 Hz 重配平） |
| **主动层** | 神通 F「护体罡气·爆发」 | 3 s 内罡气等级 **+3**、范围 **×1.5**、附加 **30% 反伤**；CD 12 s、耗真元 30 |

⚠️ **实现红线**：只做主动会导致"看不到背后"缺一层兜底；只做被动会让 F 键空置。**两层都要有**，被动是机制底座，主动是战术爆发。

---

## 三、工程配置（已落地并回读验证）

| 设置项 | 值 |
|---|---|
| `rendering/renderer/rendering_method` | `forward_plus` ✅ |
| `rendering/renderer/rendering_method.mobile` | `gl_compatibility`（保留） ✅ |
| `rendering/scaling_3d/mode` | `1`（FSR） ✅ |
| `rendering/scaling_3d/scale` | `0.85` ✅ |
| `rendering/anti_aliasing/quality/msaa_3d` | `1`（2×） ✅ |
| `rendering/textures/vram_compression/import_s3tc_bptc` | `true` ✅ |
| `physics/common/physics_ticks_per_second` | `60` ✅ |
| `physics/common/max_physics_steps_per_frame` | `4` ✅ |
| `application/config/features` | `["4.7","Forward Plus"]` ✅ |

**3D 物理层命名**：1`World_Static` 2`Player_Body` 3`Player_Hitbox` 4`Enemy_Body` 5`Enemy_Projectile` 6`Pickup` 7`Trigger_Zone` 8`Aim_Target` 9`No_Collide_Visual` 10`Debris` ✅

**Input Map（17 个动作）**：move_forward/back/left/right（WASD+方向键）、jump(Space)、sprint(Shift)、crouch(Ctrl)、dash(鼠标侧键 XBUTTON1)、fire(鼠标左)、alt_fire(鼠标右)、skill_1 飞剑(Q)、skill_2 雷罚(E)、skill_3 护体罡气(F)、ultimate(X，**预留，MVP 未绑定**)、pause(Esc)、build_ui(Tab)、toggle_debug(F3)。死区 0.2 ✅

**目录**：`res://scenes/{player,enemies,levels,fx}`、`res://scripts/{core,player,combat}`、`res://resources`、`res://shaders` ✅

---

## 四、⚠️ 团队铁律（违反会产生难排查的 bug）

### 4.1 敌人不入物理服务器（最高优先级）
```
敌人：无 Area3D、无 CollisionShape3D、不在任何物理层
  ↓ 推论
Godot 内置射线（RayCast3D / PhysicsRayQueryParameters3D /
PhysicsShapeQueryParameters3D / intersect_ray / intersect_shape）一律打不到敌人
  ↓ 强制要求
所有对敌查询（命中判定 / 范围 AoE / 最近目标 / 背后罗盘）
必须走 EnemyManager 自研 API（SoA 数据数组 + 均匀网格 4m 邻域）
  ↓ 违反后果
「射线明明指着敌人却打不中」—— 极难排查
```
⚠️ 唯一例外：`ShapeCast3D` 仅用于**闪现路径的地形检测**（层 1 `World_Static`），不用于敌人。

### 4.2 架构不退回到简单实现
正式版 220 只，必须保留 **chunk 化 MultiMesh + 均匀网格**。
MVP 分层落地：
- ✅ 现在就上：chunk 化 MultiMesh（16m 格 / 每格 64）、均匀网格（4m）
- ❌ MVP 不做：AI 分帧预算器（<150 只不需要）、流场寻路（平地无障）、VAT 烘焙（用程序化动画）

### 4.3 对象池
- 容量：预热 **256** / 峰值 **512**
- 回收：`visible=false` + `process_mode = Node.PROCESS_MODE_DISABLED`
- **禁止** `remove_child()` / `queue_free()`（防 instantiate 尖峰与 GC 抖动）
- 波次投放分 **3 帧**，每帧 ≤7 只

> 🔍 **澄清（2026-10-31）**：「分 3 帧 / 每帧 ≤7 只」是**实例化节流约束**，仅用于约束「加载页预热之外的新 `instantiate()`」（例如中途首次出现的新敌人类型）。
> **不适用于从已预热池取用（pop）** —— 池化后取用只是把槽位从 free 标为 used，零实例化成本，不受该限制约束。
> 因此**刷怪投放速率不受「每波 ≤21 只」限制**，三档时间轴无需重算。
> 唯一硬约束：**投放前必须检查池余量，无 free 槽位则跳过本次投放**（对象池本身即是节流阀）。

### 4.4 渲染开销红线
- 敌人**不投实时阴影**（`cast_shadow = OFF`），用共享贴地假阴影 quad（丢进 1 个 MultiMesh）
- 敌人共享 **1 个 ShaderMaterial**；精英染色用 `set_instance_shader_parameter()`，**禁止每只 new 材质**
- 敌人**不用骨骼动画**（MVP 用程序化动画：上下浮动 + 朝向倾斜 + 顶点着色器抖动）；精英 ≤8 可上真骨骼
- 加法混合发光：同屏覆盖 **≤40% 屏幕面积**；光晕 quad 上限 96
- 半透明统一 `render_mode blend_add, depth_draw_never, cull_back`

### 4.5 工程文件归属
`.gd` / `.tscn` / 项目设置的创建与修改**必须走 MCP 工具**，**禁止 Write/Edit 手动落盘**（会与运行中的编辑器状态冲突）。
⚠️ 子 agent 上下文默认不展开延迟加载的 MCP 工具，需显式加载 schema；若无法调用，**报告主理人由其在本上下文执行**，不要擅自手写文件。

---

## 五、性能预算与实测

### 5.1 渲染压测结果（已完成，RTX 3060 Ti / 1080p / scale 0.85 / MSAA 2×）
| 场景 | 平均 FPS | 1% low | Draw Call | VRAM |
|---|---|---|---|---|
| 基线 | **1043** | 720 | **37** | 167 MB |
| **最坏**（敌人实时阴影 + 加法半透明 + Bloom + 雾全开） | **869** | 720 | **37** | 189 MB |

**结论**：GPU 侧余量 **14 倍**，渲染完全不是瓶颈。**风险已 100% 转移到 CPU 侧**。

### 5.2 CPU 侧预算（待实测）
- 通过线：同屏 220 敌人跑完整 AI（追击 + 分离 + 命中判定）+ 24 飞剑并发 + 96 飘字，**总 CPU 帧时间 ≤ 8 ms**（16.6 ms 预算留一半给渲染与系统）

### 5.3 降级顺序（硬约束，先榨渲染侧，最后才砍玩法）
```
① 关敌人实时阴影
② 粒子减半 / 光晕 quad 上限收紧
③ scaling_3d_scale 1.0 → 0.85 → 0.75
④ 关 Bloom
⑤ 最后才降同屏数：220 → 160 → 120 → 80
```
**豁免**：飞剑·法宝自发光、伤害飘字、命中反馈**不参与任何削减**（核心打击感）。

---

## 六、MVP 范围

**一句话**：一个竞技场 + 一种小怪 + 手动御剑 + 法宝飞剑 + 12 词条 + 3 选 1，能玩 6 分钟。

**必须有（13 项）**：FPS 控制器（WASD+鼠标+无限冲刺+闪现含无敌帧）· 剑修飞剑主攻击 · 小鬼（直线追击+接触伤害+死亡表现）· 波次刷怪（**只做前 6 分钟**，含扇区生成+现形+节流）· 灵石吸取→升级→3选1卡牌 UI（完全暂停）· 最少 12 词条 · 万剑诀神通（Q，24 剑，CD 8s）· 境界突破最简表现 · 地面罗盘指示器 · 眩晕安全设置页 · 最小 HUD · 死亡/结算面板 · 平坦圆形竞技场（半径 40–50m）

**可砍**：弓手 · 精英 · Boss · 元进度功能（**数据结构预留**）· 坊市 · 雷修/体修 · 完整境界演出 · 音效音乐（**但命中视觉反馈必须有**）· 存档 · 手柄

**明确不做**：多房间/关卡推进 · 词条重铸 Reroll · 联机 · A*/导航网格寻路 · 真实物理弹道 · 开放大地图 · 剧情/NPC · 程序化关卡生成 · 物理破坏

---

## 七、目录约定

```
res://
├── scenes/{player,enemies,levels,fx}
├── scripts/{core,player,combat}
├── resources/          # 敌人/技能/波次 .tres
├── shaders/
└── docs/               # 玩法案 / 技术约束 / 本基线文档
```

---

## 八、待办

1. ⏳ **CPU 侧压测**（当前最高优先级）：220 敌人完整 AI + 均匀网格分离 + 24 飞剑并发 + 96 飘字，通过线 ≤8 ms
2. ⏳ 建 `arena.tscn`（竞技场）+ `player.tscn`
3. ⏳ 实现 `EnemyManager` / `SpatialGrid` / `ObjectPool`（`scripts/core/`）
4. ⏳ 策划按"不加引导"定稿 v0.4 final

---

## 九、⏳ 待查证项（编码前必须逐条核对，不得直接照抄）

| 优先级 | 关键词 |
|---|---|
| 🔴 P0 | `Environment glow_enabled compatibility renderer Godot 4` |
| 🔴 P0 | `GPUParticles3D forward_plus support Godot 4`（Forward+ 下应已可用，待确认） |
| 🟠 P1 | `Node process_mode PROCESS_MODE_DISABLED Godot 4` |
| 🟠 P1 | `RingMesh Godot 4 inner_radius outer_radius orientation` |
| 🟠 P1 | `ShapeCast3D force_shapecast_update get_closest_collision_safe_fraction Godot 4` |
| 🟠 P1 | `WorldBoundaryShape3D Godot 4` |
| 🟠 P1 | `MultiMesh visible_instance_count instance_count buffer Godot 4` |
| 🟠 P1 | `INSTANCE_CUSTOM spatial shader Godot 4 MultiMesh custom data` |
| 🟡 P2 | `Environment tonemap_mode AGX Godot 4` |
| 🟡 P2 | `StandardMaterial3D emission_intensity vs emission_energy_multiplier Godot 4` |
| 🟡 P2 | `set_instance_shader_parameter Godot 4` |
| 🟡 P2 | `GeometryInstance3D visibility_range_begin Godot 4` + MultiMesh 是否支持 |
| 🟡 P2 | `CompositorEffect Compositor Godot 4`（Forward+ 下可用） |
| 🟢 P3 | `Input set_use_accumulated_input Godot 4` / `SceneTree create_timer ignore_time_scale` / `DisplayServer window_set_vsync_mode` |
