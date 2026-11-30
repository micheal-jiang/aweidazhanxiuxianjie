class_name AuraWeapon
extends WeaponBase
## 光环武器：以玩家为中心，每 tick 结算一次范围伤害。
## 覆盖：灵压环（大范围低伤）、寒冰环（小范围 + 减速，减速待接状态系统）。
##
## 没有"目标"概念 —— 光环永远开着，所以 _try_fire() 恒返回 true，
## 由 WeaponBase 的冷却机制按 tick_interval 节流。

var _pulse := 0.0


func _try_fire() -> bool:
	var r: float = radius_value()
	hit_blast(ctx.player.global_position, r, final_damage())
	# 每 4 跳才闪一次，否则 0.5 秒一次的爆炸会把画面糊死
	_pulse += 1.0
	if fmod(_pulse, 4.0) < 0.5:
		ctx.vfx.burst_impact(elem(), ctx.player.global_position, r * 0.5)
	ctx.events.weapon_fired.emit(def.id, ctx.player.global_position, Vector3.FORWARD)
	return true
