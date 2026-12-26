#  tools/selftest.gd —— headless 自检
#
#  house_model.gd 是纯数据（不碰任何节点），所以它能脱离窗口单跑。
#  这里检查的是「导出的 JSON 游戏那边读不读得进去」——
#  格式必须跟 godot_demo/sim.gd 的 _custom_ok / _carve_custom 完全一致。
#
#  用法（在 工具\房子编辑器 目录里）：
#    "…\Godot_v4.7.2-stable_win64.exe" --headless --path . --script res://tools/selftest.gd
#
#  退出码 0 = 通过，1 = 有问题。
extends SceneTree

const HouseModel := preload("res://house_model.gd")

var bad := 0


func _initialize() -> void:
	print("═══════════════════════════════════════")
	print("  房子编辑器 —— 数据模型自检")
	print("═══════════════════════════════════════")

	bad += _check_size()
	bad += _check_blank()
	bad += _check_room()
	bad += _check_erase()
	bad += _check_rooms_list()
	bad += _check_stamp()
	bad += _check_json()

	print("───────────────────────────────────────")
	if bad == 0:
		print("  全部通过")
	else:
		print("  有 %d 处不对" % bad)
	quit(1 if bad > 0 else 0)


## 一个方块 = 10cm。地块尺寸按米换算。
func _check_size() -> int:
	var m := HouseModel.new(130, 110)
	if m.w != 130 or m.h != 110:
		printerr("[FAIL] 格子数不对")
		return 1
	if absf(m.mw() - 13.0) > 0.001 or absf(m.mh() - 11.0) > 0.001:
		printerr("[FAIL] 米数不对：%.2f×%.2f" % [m.mw(), m.mh()])
		return 1
	m.resize_meters(5.0, 4.0)
	if m.w != 50 or m.h != 40:
		printerr("[FAIL] 按米改尺寸不对：%d×%d" % [m.w, m.h])
		return 1
	print("  OK  一个方块 10cm，尺寸按米换算")
	return 0


## 新的地块是**空的** —— 不再自动围一圈外圈砖。
func _check_blank() -> int:
	var m := HouseModel.new(130, 110)
	for y in m.h:
		for x in m.w:
			if m.get_cell(x, y) != " ":
				printerr("[FAIL] 新地块不是空的：(%d,%d)=%s" % [x, y, m.get_cell(x, y)])
				return 1
	print("  OK  没有自动外围砖，地块一开始是空的")
	return 0


## 拖框建房间：四边是砖，里面是地板。
func _check_room() -> int:
	var m := HouseModel.new(130, 110)
	var r := m.fill_room(10, 10, 40, 50)
	if r.size.x != 31 or r.size.y != 41:
		printerr("[FAIL] 房间尺寸不对")
		return 1
	if m.get_cell(10, 10) != "#" or m.get_cell(40, 50) != "#":
		printerr("[FAIL] 房间四边不是砖")
		return 1
	if m.get_cell(20, 20) != ".":
		printerr("[FAIL] 房间里面不是地板")
		return 1
	# 砖厚就是一格 = 10cm：边上是砖，再往里一格就是地板
	if m.get_cell(10, 20) != "#":
		printerr("[FAIL] 边上不是砖")
		return 1
	if m.get_cell(11, 20) != ".":
		printerr("[FAIL] 砖厚不对，应该只有一格")
		return 1
	# 拖线铺砖
	m.stroke_line(60, 10, 60, 30)
	if m.get_cell(60, 20) != "#":
		printerr("[FAIL] 拖出来的砖不对")
		return 1
	print("  OK  拖框建房间 / 拖线铺砖（砖厚 10cm）")
	return 0


## 擦一格：砖变地板，地板变空。
func _check_erase() -> int:
	var m := HouseModel.new(130, 110)
	m.fill_room(10, 10, 40, 50)
	m.erase_cell(10, 10)
	if m.get_cell(10, 10) != ".":
		printerr("[FAIL] 砖擦不掉")
		return 1
	m.erase_cell(20, 20)
	if m.get_cell(20, 20) != " ":
		printerr("[FAIL] 地板擦不干净")
		return 1
	# 越界不炸
	m.erase_cell(-1, -1)
	m.set_cell(999, 999, "#")
	if not m.in_bounds(999, 999):
		pass
	else:
		printerr("[FAIL] 越界写进去了")
		return 1
	print("  OK  擦除 / 越界不炸")
	return 0


## 房间名去重 + 列表。
func _check_rooms_list() -> int:
	var m := HouseModel.new(130, 110)
	m.add_room("堂屋", 1, 1, 30, 30)
	m.add_room("堂屋", 40, 1, 30, 30)
	if m.rooms.size() != 2:
		printerr("[FAIL] 房间没加上")
		return 1
	if String(m.rooms[0]["name"]) == String(m.rooms[1]["name"]):
		printerr("[FAIL] 房间名没去重")
		return 1
	print("  OK  房间名去重")
	return 0


## 内容范围 + 蓝图盖章。
func _check_stamp() -> int:
	var m := HouseModel.new(130, 110)
	if m.content_rect().size.x != 0:
		printerr("[FAIL] 空地块不该有内容范围")
		return 1
	m.fill_room(10, 10, 40, 50)
	m.stroke_line(60, 10, 60, 30)
	var rect := m.content_rect()
	print("      content_rect=", rect.position, " size=", rect.size)
	if rect.position.x != 10 or rect.position.y != 10:
		printerr("[FAIL] 内容范围起点不对")
		return 1
	if rect.size.x != 51:
		printerr("[FAIL] 内容范围宽度不对：%d" % rect.size.x)
		return 1
	# 盖章：把那块内容搬到别处（要放得下，别贴边被裁掉）
	var g: Array = []
	for y in range(rect.size.y):
		var row := ""
		for x in range(rect.size.x):
			row += m.get_cell(rect.position.x + x, rect.position.y + y)
		g.append(row)
	var m2 := HouseModel.new(130, 110)
	var r := m2.stamp(g, rect.size.x, rect.size.y, 70, 40)
	if r.size.x != rect.size.x or r.size.y != rect.size.y:
		printerr("[FAIL] 盖章范围不对 %d×%d" % [r.size.x, r.size.y])
		return 1
	if m2.get_cell(70, 40) != "#":
		printerr("[FAIL] 盖章没盖上")
		return 1
	if m2.get_cell(10, 10) != " ":
		printerr("[FAIL] 盖章污染了原地")
		return 1
	print("  OK  内容范围 / 蓝图盖章")
	return 0


## 导出的 JSON —— 格式必须跟游戏那边一致。
func _check_json() -> int:
	var m := HouseModel.new(130, 110)
	m.title = "测试房"
	m.is_main = true
	m.fill_room(1, 1, 30, 30)
	m.add_room("堂屋", 1, 1, 30, 30)
	m.set_cell(4, 4, "+")
	var d := m.to_dict()

	for k in ["version", "name", "main", "cell", "w", "h", "floors", "grid", "rooms"]:
		if not d.has(k):
			printerr("[FAIL] 导出少了字段: %s" % k)
			return 1
	if absf(float(d["cell"]) - 0.1) > 0.0001:
		printerr("[FAIL] cell 不是 0.1")
		return 1
	var grid: Array = d["grid"]
	if grid.size() != m.h:
		printerr("[FAIL] grid 行数不对")
		return 1
	for row in grid:
		if String(row).length() != m.w:
			printerr("[FAIL] grid 每行长度不对: %d" % String(row).length())
			return 1
		for c in String(row):
			if c not in ["#", "|", "+", "W", ".", " "]:
				printerr("[FAIL] grid 里有非法字符: %s" % c)
				return 1

	# 来回读一遍
	var m2 := HouseModel.new()
	if not m2.from_dict(d):
		printerr("[FAIL] 自己读不回来")
		return 1
	if m2.w != m.w or m2.h != m.h:
		printerr("[FAIL] 读回来尺寸变了")
		return 1
	if m2.get_cell(4, 4) != "+":
		printerr("[FAIL] 读回来门没了")
		return 1
	if m2.rooms.size() != 1:
		printerr("[FAIL] 读回来房间没了")
		return 1

	# 游戏那边的 _custom_ok 规则：尺寸在合理范围、行数够、每行长度够
	var m3 := HouseModel.new()
	if m3.from_dict({"w": 130, "h": 110, "grid": []}):
		printerr("[FAIL] 没 grid 也放行了")
		return 1
	print("  OK  导出 JSON 格式跟游戏一致，来回读得通")
	return 0
