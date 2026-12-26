# -*- coding: utf-8 -*-
"""探针：10cm 细网格房子在游戏里落位对不对。

跑法：
    godot --headless --path godot_demo --script res://tools/probe_fine.gd

查七件事：
    1. 细网格的坐标换算对不对（墙里 = 实心，屋里 = 空）
    2. 门那格通不通
    3. 玩家 0.6 米宽，能不能从 10cm 厚的墙里钻过去
    4. 从屋外一眼能看见屋里（门洞通视）
    5. 隔着墙看不见
    6. 门那一粗格整个是通的
    7. 从屋外一步步走进屋里，走不走得通
"""
extends SceneTree

const Sim = preload("res://sim.gd")

var fails := 0


func _ok(cond: bool, what: String) -> void:
	if cond:
		print("  [过] ", what)
	else:
		fails += 1
		print("  [挂] ", what)


func _init() -> void:
	var cfg: Dictionary = {}
	var f := FileAccess.open("res://data/tune.json", FileAccess.READ)
	if f != null:
		cfg = JSON.parse_string(f.get_as_text())
		f.close()
	var s := Sim.new()
	s.setup(cfg, 4242)

	print("=== 细网格房子 ===")
	print("  自定义房子数 = ", s.custom_houses.size())
	print("  细网格块数   = ", s.custom_fine.size())
	if s.custom_fine.is_empty():
		print("  没有细网格！")
		quit(1)
		return

	var hd: Dictionary = s.custom_fine[0]
	var cell := float(hd["cell"])
	var fw := int(hd["fw"])
	var fh := int(hd["fh"])
	var chars: PackedByteArray = hd["chars"]
	var ox := float(hd["x"])
	var oy := float(hd["y"])
	var per := int(round(1.0 / cell))
	print("  一格 = %s 米，%d×%d 格，原点 (%.1f, %.1f)"
			% [str(cell), fw, fh, ox, oy])

	# ── 找一扇门（门框信息里有它的细格位置和墙延展方向）──
	var dfr: Dictionary = {}
	for f2 in s.door_frames:
		var d2: Dictionary = f2
		if bool(d2.get("fine", false)):
			dfr = d2
			break
	_ok(not dfr.is_empty(), "找得到自定义房子的门框")
	if dfr.is_empty():
		quit(1)
		return

	var axis_y := bool(dfr["axis_y"])
	var fx := int(dfr["fx"])
	var fy := int(dfr["fy"])
	var cx := int(dfr["cx"])
	var cy := int(dfr["cy"])
	# 门洞沿墙开 1 米（玩家钻不过 10cm 的缝，那一粗格整个打通）
	var gap := Vector2.ZERO
	var perp := Vector2.ZERO
	if axis_y:
		gap = Vector2(ox + (float(fx) + 0.5) * cell,
				oy + (float(cy * per) + float(per) * 0.5) * cell)
		perp = Vector2(1.0, 0.0)
	else:
		gap = Vector2(ox + (float(cx * per) + float(per) * 0.5) * cell,
				oy + (float(fy) + 0.5) * cell)
		perp = Vector2(0.0, 1.0)
	print("  门在细格 (%d,%d)，墙沿 %s 延展" % [fx, fy, "Y" if axis_y else "X"])
	print("  门洞中心 = (%.2f, %.2f)" % [gap.x, gap.y])

	var pr := float(cfg["player"]["radius"])
	print("  玩家半径 = %s 米（宽 %s 米）" % [str(pr), str(pr * 2.0)])

	# ── 1. 坐标换算 ──
	var door_cell := Vector2(ox + (float(fx) + 0.5) * cell,
			oy + (float(fy) + 0.5) * cell)
	_ok(s._fine_char(door_cell) == Sim.CH_DOOR, "门那格读出来是门")
	_ok(not s._solid_at(door_cell), "门那格不是实心的")
	_ok(not s._solid_at(gap + perp * 1.5), "门洞里侧是空的（屋里）")
	_ok(not s._solid_at(gap - perp * 1.5), "门洞外侧是空的（屋外）")

	# ── 2. 一段正经的墙（不能是门、也不能挨着门那一粗格）──
	var wall_fx := -1
	var wall_fy := -1
	for ty in fh:
		for tx in fw:
			if int(chars[ty * fw + tx]) != Sim.CH_EDGE:
				continue
			if ty / per == cy and tx / per == cx:
				continue
			wall_fx = tx
			wall_fy = ty
			break
		if wall_fx >= 0:
			break
	var wall_w := Vector2.ZERO
	if wall_fx >= 0:
		wall_w = Vector2(ox + (float(wall_fx) + 0.5) * cell,
				oy + (float(wall_fy) + 0.5) * cell)
		print("  取一段墙：细格 (%d,%d) → 世界 (%.2f, %.2f)"
				% [wall_fx, wall_fy, wall_w.x, wall_w.y])
	_ok(wall_fx >= 0, "找得到一段墙")
	_ok(s._fine_char(wall_w) == Sim.CH_EDGE, "墙那格读出来是墙")
	_ok(s._solid_at(wall_w), "墙那格是实心的")
	_ok(s._blocked(wall_w, pr), "玩家站不进墙里（10cm 厚也拦得住）")

	# ── 3. 玩家钻门 ──
	_ok(not s._blocked(gap, pr), "玩家能站在门洞里")
	_ok(not s._blocked(gap + perp * 0.6, pr), "玩家能贴着门洞站")

	# ── 4. 视线 ──
	var outside := gap - perp * 1.5
	var inside := gap + perp * 1.5
	_ok(s._los(outside.x, outside.y, inside.x, inside.y), "从屋外能看见屋里（门洞通视）")
	if wall_fx >= 0:
		var wperp := Vector2.ZERO
		# 墙是横的还是竖的？横着就沿 Y 看，竖着就沿 X 看
		var wn := s._fine_char(wall_w + Vector2(cell, 0.0))
		if wn == Sim.CH_EDGE:
			wperp = Vector2(1.0, 0.0)
		else:
			wperp = Vector2(0.0, 1.0)
		_ok(not s._los((wall_w - wperp * 0.6).x, (wall_w - wperp * 0.6).y,
				(wall_w + wperp * 0.6).x, (wall_w + wperp * 0.6).y),
				"隔着 10cm 墙看不见")

	# ── 5. 门那一粗格整个是通的 ──
	var coarse_door := Vector2i(int(floor(gap.x)), int(floor(gap.y)))
	var ci := coarse_door.y * s.map_w + coarse_door.x
	_ok(s.grid[ci] == 0, "门那格在粗网格上是通的（%d,%d）" % [coarse_door.x, coarse_door.y])
	var blocked_in_coarse := 0
	for ty in range(coarse_door.y * per, mini((coarse_door.y + 1) * per, fh)):
		for tx in range(coarse_door.x * per, mini((coarse_door.x + 1) * per, fw)):
			var cc := int(chars[ty * fw + tx])
			if cc == Sim.CH_EDGE or cc == Sim.CH_INNER or cc == Sim.CH_WIN:
				blocked_in_coarse += 1
	_ok(blocked_in_coarse == 0, "门那一粗格里没有细墙挡路（剩 %d 格）" % blocked_in_coarse)

	# ── 6. 从屋外一步步走进屋里 ──
	var start := gap - perp * 1.5
	var goal := gap + perp * 1.5
	var ent: Dictionary = {"x": start.x, "y": start.y}
	var steps := 60
	var moved := true
	for i in steps:
		var t := float(i + 1) / float(steps)
		var target := start.lerp(goal, t)
		s._move_axis(ent, target, pr)
		if Vector2(ent["x"], ent["y"]).distance_to(target) > 0.02:
			moved = false
			break
	_ok(moved, "从屋外一路走进屋里（%.2f → %.2f）" % [start.x, goal.x])
	_ok(Vector2(ent["x"], ent["y"]).distance_to(goal) < 0.05, "人真的到了屋里")

	# ── 7. 门附近的细网格长啥样 ──
	print("=== 门附近细网格（# 墙 + 门 . 空） ===")
	for ty in range(maxi(0, fy - 12), mini(fh, fy + 13)):
		var line := ""
		for tx in range(maxi(0, fx - 12), mini(fw, fx + 13)):
			var cc := int(chars[ty * fw + tx])
			if cc == Sim.CH_EDGE or cc == Sim.CH_INNER:
				line += "#"
			elif cc == Sim.CH_DOOR:
				line += "+"
			elif cc == Sim.CH_WIN:
				line += "W"
			elif cc == Sim.CH_FLOOR:
				line += "."
			else:
				line += " "
		print("  %3d %s" % [ty, line])

	print("=== 结果 ===")
	if fails == 0:
		print("  全部通过")
	else:
		print("  挂了 %d 项" % fails)
	quit(0 if fails == 0 else 1)
