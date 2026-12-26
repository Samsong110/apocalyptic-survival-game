extends RefCounted

## 房子的数据模型 —— 纯数据，不碰任何节点，所以能 headless 跑。
##
## 格式跟游戏那边（godot_demo/sim.gd 的 _custom_ok / _carve_custom）**完全一致**：
## 导出的 JSON 直接覆盖 godot_demo/custom_houses.json，游戏就能读。
##
## ══ 格子 ══
## 一个方块 = 10 厘米 × 10 厘米（CELL 米）。地面网格也是这么划的。
## 网格尺寸用「格数」记，尺寸用「米」记（w * CELL）。
##
## 格子字符：
##   '#' 砖   '|' 砖（旧数据）   '+' 门   'W' 窗   '.' 地板   ' ' 空
##
## **没有自动生成的外圈砖** —— 外围也是自己一块块搭的。

const CELL := 0.1              ## 一个方块 = 10cm × 10cm
const EDGE := "#"    # 砖
const INNER := "|"   # 砖（旧数据，现在不写）
const DOOR := "+"    # 门
const WIN := "W"     # 窗
const FLOOR := "."   # 地板
const EMPTY := " "   # 空

var w := 130                 # 网格宽（格）
var h := 110                 # 网格深（格）
var title := "我的房子"
var is_main := true
var cells: Array = []        # cells[y][x] 是 1 字符的 String
var rooms: Array[Dictionary] = []


func _init(pw: int = 130, ph: int = 110) -> void:
	resize(pw, ph)


# ── 尺寸 ────────────────────────────────────────────────────

## 改尺寸（格）。旧内容会搬过来，放不下的丢。
func resize(nw: int, nh: int) -> void:
	var ow := w
	var oh := h
	var old := cells
	w = clampi(nw, 10, 400)
	h = clampi(nh, 10, 400)
	var g: Array = []
	for y in h:
		var row: Array = []
		for x in w:
			row.append(EMPTY)
		g.append(row)
	cells = g
	if not old.is_empty():
		for y in mini(oh, h):
			for x in mini(ow, w):
				g[y][x] = old[y][x]
	# 房间跟着裁
	var kept: Array[Dictionary] = []
	for r in rooms:
		if int(r["x"]) < w and int(r["y"]) < h:
			var rr: Dictionary = (r as Dictionary).duplicate()
			rr["w"] = mini(int(r["w"]), w - int(r["x"]))
			rr["h"] = mini(int(r["h"]), h - int(r["y"]))
			kept.append(rr)
	rooms = kept


## 按「米」改尺寸。13 米 × 11 米 = 130 × 110 格。
func resize_meters(mw: float, mh: float) -> void:
	resize(roundi(mw / CELL), roundi(mh / CELL))


func mw() -> float:
	return float(w) * CELL


func mh() -> float:
	return float(h) * CELL


func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < w and y < h


# ── 格子 ────────────────────────────────────────────────────

func get_cell(x: int, y: int) -> String:
	if not in_bounds(x, y):
		return EMPTY
	return String(cells[y][x])


func set_cell(x: int, y: int, c: String) -> void:
	if not in_bounds(x, y):
		return
	cells[y][x] = c


## 擦一格：砖变地板，地板变空，门窗变地板。
func erase_cell(x: int, y: int) -> void:
	if not in_bounds(x, y):
		return
	var c := get_cell(x, y)
	if c == FLOOR:
		cells[y][x] = EMPTY
	elif c == EDGE or c == INNER or c == DOOR or c == WIN:
		cells[y][x] = FLOOR
	else:
		cells[y][x] = EMPTY


func is_wall(x: int, y: int) -> bool:
	var c := get_cell(x, y)
	return c == EDGE or c == INNER or c == DOOR or c == WIN


## 这一格是不是「实心砖」（门和窗不算实心，但可以开门窗）。
func is_solid_wall(x: int, y: int) -> bool:
	var c := get_cell(x, y)
	return c == EDGE or c == INNER


# ── 矩形 / 线段 ─────────────────────────────────────────────

## 矩形四边描成**砖**（**砖厚 = 一格 = 10cm**），内部铺地板。返回房间矩形。
func fill_room(x0: int, y0: int, x1: int, y1: int) -> Rect2i:
	var ax := clampi(mini(x0, x1), 0, w - 1)
	var bx := clampi(maxi(x0, x1), 0, w - 1)
	var ay := clampi(mini(y0, y1), 0, h - 1)
	var by := clampi(maxi(y0, y1), 0, h - 1)
	for y in range(ay, by + 1):
		for x in range(ax, bx + 1):
			if x == ax or x == bx or y == ay or y == by:
				set_cell(x, y, EDGE)
			else:
				cells[y][x] = FLOOR
	return Rect2i(ax, ay, bx - ax + 1, by - ay + 1)


## 一条直线（曼哈顿路径：先走 x 再走 y）。起点也画进去。
##
## kind 默认铺 EDGE —— **砖就一种**，不再分外墙内墙两种颜色。
## 返回真正改动的格数（没改动就不用重建画面）。
func stroke_line(x0: int, y0: int, x1: int, y1: int, kind: String = EDGE) -> int:
	var n := 0
	var cx := x0
	var cy := y0
	if get_cell(cx, cy) != kind:
		set_cell(cx, cy, kind)
		n += 1
	while cx != x1:
		cx += signi(x1 - cx)
		if get_cell(cx, cy) != kind:
			set_cell(cx, cy, kind)
			n += 1
	while cy != y1:
		cy += signi(y1 - cy)
		if get_cell(cx, cy) != kind:
			set_cell(cx, cy, kind)
			n += 1
	return n


## 把另一块（蓝图）贴上来。ox/oy 是目标左上角的格坐标。
## 越界的部分不贴 —— 宁可少贴也别把房子撑出地块。
func stamp(src_cells: Array, sw: int, sh: int, ox: int, oy: int) -> Rect2i:
	var x0 := maxi(0, ox)
	var y0 := maxi(0, oy)
	var x1 := mini(w - 1, ox + sw - 1)
	var y1 := mini(h - 1, oy + sh - 1)
	if x1 < x0 or y1 < y0:
		return Rect2i(ox, oy, 0, 0)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var c := String(src_cells[y - oy][x - ox])
			if c == EMPTY:
				continue
			cells[y][x] = c
	return Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1)


# ── 房间 ────────────────────────────────────────────────────

func add_room(rname: String, x: int, y: int, rw: int, rh: int) -> Dictionary:
	var r := {"name": unique_room_name(rname), "x": x, "y": y, "w": rw, "h": rh}
	rooms.append(r)
	return r


func remove_room(i: int) -> void:
	if i >= 0 and i < rooms.size():
		rooms.remove_at(i)


## 房间名去重：堂屋、堂屋2、堂屋3…
func unique_room_name(base: String) -> String:
	if base.strip_edges() == "":
		base = "房间"
	var n := base
	for k in range(1, 999):
		var dup := false
		for r in rooms:
			if String(r["name"]) == n:
				dup = true
				break
		if not dup:
			return n
		n = "%s%d" % [base, k + 1]
	return n


# ── 统计 ────────────────────────────────────────────────────

func stats() -> Dictionary:
	var doors := 0
	var wins := 0
	var bricks := 0
	var area := 0
	for y in h:
		for x in w:
			var c := get_cell(x, y)
			if c == DOOR:
				doors += 1
			elif c == WIN:
				wins += 1
			elif c == INNER or c == EDGE:
				bricks += 1
			elif c == FLOOR:
				area += 1
	return {"doors": doors, "wins": wins, "bricks": bricks, "area": area}


# ── JSON ────────────────────────────────────────────────────

func to_dict() -> Dictionary:
	var grid: Array = []
	for y in h:
		var row := ""
		for x in w:
			row += get_cell(x, y)
		grid.append(row)
	var rs: Array = []
	for r in rooms:
		rs.append({
			"name": String(r["name"]),
			"x": int(r["x"]), "y": int(r["y"]),
			"w": int(r["w"]), "h": int(r["h"]),
		})
	return {
		"version": 2,
		"name": title,
		"main": is_main,
		"cell": CELL,
		"w": w, "h": h, "floors": 1,
		"grid": grid,
		"rooms": rs,
	}


func from_dict(d: Dictionary) -> bool:
	var gw := int(d.get("w", 0))
	var gh := int(d.get("h", 0))
	if gw < 10 or gh < 10 or gw > 400 or gh > 400:
		return false
	var rows: Array = d.get("grid", [])
	if rows.size() < gh:
		return false
	w = gw
	h = gh
	title = String(d.get("name", "我的房子"))
	is_main = bool(d.get("main", true))
	cells = []
	for y in gh:
		var row := String(rows[y])
		var arr: Array = []
		for x in gw:
			arr.append(row.substr(x, 1) if x < row.length() else EMPTY)
		cells.append(arr)
	rooms.clear()
	for r in d.get("rooms", []):
		if typeof(r) != TYPE_DICTIONARY:
			continue
		var rd: Dictionary = r
		rooms.append({
			"name": String(rd.get("name", "房间")),
			"x": int(rd.get("x", 0)), "y": int(rd.get("y", 0)),
			"w": int(rd.get("w", 1)), "h": int(rd.get("h", 1)),
		})
	return true


func to_json() -> String:
	return JSON.stringify(to_dict(), "  ", false)


## 只取「有内容」的那一块 —— 存蓝图时用它，别把整块空地也存进去。
func content_rect() -> Rect2i:
	var x0 := w
	var y0 := h
	var x1 := -1
	var y1 := -1
	for y in h:
		for x in w:
			if get_cell(x, y) == EMPTY:
				continue
			x0 = mini(x0, x)
			y0 = mini(y0, y)
			x1 = maxi(x1, x)
			y1 = maxi(y1, y)
	if x1 < 0:
		return Rect2i()
	return Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1)
