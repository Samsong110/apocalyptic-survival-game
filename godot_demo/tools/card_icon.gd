# ══════════════════════════════════════════════════════════════
#  tools/card_icon.gd — 建造卡片上的小图标
#
#  自绘，不用任何美术资源。
#  每件工事一个图形，线条是深色、填充是分类色 —— 分类一眼就分得开。
# ══════════════════════════════════════════════════════════════
extends Control

## 工事 id
var id := ""
## 分类色（生存=青绿 / 防御=钢蓝 / 攻击=铁锈红）
var tint := Color(0.92, 0.86, 0.70)
## 买不起的时候整张卡片压暗
var dim := false


func _draw() -> void:
	var w := size.x
	var h := size.y
	var c := tint
	var line := Color(0.12, 0.10, 0.08, 0.92)
	if dim:
		c = c.lerp(Color(0.30, 0.28, 0.26), 0.62)
	match id:
		"brazier":
			_brazier(c, line, w, h)
		"shelf":
			_shelf(c, line, w, h)
		"spike":
			_spike(c, line, w, h)
		"barricade":
			_barricade(c, line, w, h)
		"doorbar":
			_doorbar(c, line, w, h)
		"trap":
			_trap(c, line, w, h)
		"ballista":
			_ballista(c, line, w, h)
		"bedroll":
			_bedroll(c, line, w, h)
		"toolbox":
			_toolbox(c, line, w, h)
		"irongate":
			_irongate(c, line, w, h)
		"firemine":
			_firemine(c, line, w, h)
		"chop":
			_chop(c, line, w, h)
		"salvage":
			_salvage(c, line, w, h)
		"loot":
			_loot(c, line, w, h)
		_:
			draw_rect(Rect2(0, 0, w, h), c, true)


## 石圈里一团火
func _brazier(c: Color, line: Color, w: float, h: float) -> void:
	var cx := w * 0.5
	# 火苗
	draw_colored_polygon(PackedVector2Array([
		Vector2(cx, h * 0.10), Vector2(cx + w * 0.20, h * 0.48),
		Vector2(cx + w * 0.09, h * 0.60), Vector2(cx - w * 0.09, h * 0.60),
		Vector2(cx - w * 0.20, h * 0.48)]), c)
	# 内焰
	draw_colored_polygon(PackedVector2Array([
		Vector2(cx, h * 0.30), Vector2(cx + w * 0.10, h * 0.55),
		Vector2(cx - w * 0.10, h * 0.55)]), Color(1.0, 0.92, 0.60))
	# 碗
	draw_colored_polygon(PackedVector2Array([
		Vector2(cx - w * 0.30, h * 0.62), Vector2(cx + w * 0.30, h * 0.62),
		Vector2(cx + w * 0.20, h * 0.86), Vector2(cx - w * 0.20, h * 0.86)]),
		Color(0.42, 0.40, 0.37))
	draw_line(Vector2(cx - w * 0.30, h * 0.62), Vector2(cx + w * 0.30, h * 0.62), line, 2.0)


## 靠墙的木架子，板上堆着料
func _shelf(c: Color, line: Color, w: float, h: float) -> void:
	var x0 := w * 0.18
	var x1 := w * 0.82
	# 四根立柱
	draw_line(Vector2(x0, h * 0.12), Vector2(x0, h * 0.90), line, 2.5)
	draw_line(Vector2(x1, h * 0.12), Vector2(x1, h * 0.90), line, 2.5)
	# 两层横板
	draw_line(Vector2(x0, h * 0.50), Vector2(x1, h * 0.50), line, 3.0)
	draw_line(Vector2(x0, h * 0.88), Vector2(x1, h * 0.88), line, 3.0)
	# 板上的料
	draw_rect(Rect2(w * 0.26, h * 0.30, w * 0.16, h * 0.20), c, true)
	draw_rect(Rect2(w * 0.48, h * 0.34, w * 0.14, h * 0.16), c.lightened(0.15), true)
	draw_rect(Rect2(w * 0.30, h * 0.66, w * 0.20, h * 0.20), c, true)


## 三根削尖的木桩
func _spike(c: Color, line: Color, w: float, h: float) -> void:
	for k in range(3):
		var cx := w * (0.26 + 0.24 * float(k))
		draw_colored_polygon(PackedVector2Array([
			Vector2(cx, h * 0.10), Vector2(cx + w * 0.08, h * 0.78),
			Vector2(cx - w * 0.08, h * 0.78)]), c)
		draw_line(Vector2(cx, h * 0.10), Vector2(cx - w * 0.08, h * 0.78), line, 1.6)
		draw_line(Vector2(cx, h * 0.10), Vector2(cx + w * 0.08, h * 0.78), line, 1.6)
	# 地
	draw_line(Vector2(w * 0.10, h * 0.82), Vector2(w * 0.90, h * 0.82), line, 2.5)


## 交叉的板子
func _barricade(c: Color, line: Color, w: float, h: float) -> void:
	draw_line(Vector2(w * 0.16, h * 0.20), Vector2(w * 0.82, h * 0.78), c, 6.0)
	draw_line(Vector2(w * 0.84, h * 0.20), Vector2(w * 0.18, h * 0.78), c, 6.0)
	draw_line(Vector2(w * 0.16, h * 0.20), Vector2(w * 0.82, h * 0.78), line, 1.4)
	draw_line(Vector2(w * 0.84, h * 0.20), Vector2(w * 0.18, h * 0.78), line, 1.4)
	# 中间一条横木
	draw_line(Vector2(w * 0.10, h * 0.52), Vector2(w * 0.90, h * 0.52), Color(0.34, 0.25, 0.16), 4.0)


## 门框里顶着一根横木
func _doorbar(c: Color, line: Color, w: float, h: float) -> void:
	# 门框
	draw_line(Vector2(w * 0.20, h * 0.12), Vector2(w * 0.20, h * 0.88), line, 3.0)
	draw_line(Vector2(w * 0.80, h * 0.12), Vector2(w * 0.80, h * 0.88), line, 3.0)
	draw_line(Vector2(w * 0.20, h * 0.12), Vector2(w * 0.80, h * 0.12), line, 3.0)
	# 横木
	draw_line(Vector2(w * 0.14, h * 0.50), Vector2(w * 0.86, h * 0.50), c, 7.0)
	# 斜撑
	draw_line(Vector2(w * 0.24, h * 0.56), Vector2(w * 0.42, h * 0.86), c, 3.0)
	draw_line(Vector2(w * 0.76, h * 0.56), Vector2(w * 0.58, h * 0.86), c, 3.0)


## 地上的一片刺
func _trap(c: Color, line: Color, w: float, h: float) -> void:
	# 挖开的土
	draw_rect(Rect2(w * 0.10, h * 0.62, w * 0.80, h * 0.24), Color(0.16, 0.13, 0.10, 0.85), true)
	# 刺
	for k in range(4):
		var cx := w * (0.24 + 0.17 * float(k))
		draw_line(Vector2(cx, h * 0.60), Vector2(cx + w * 0.05, h * 0.28), c, 2.6)
		draw_line(Vector2(cx + w * 0.05, h * 0.28), Vector2(cx + w * 0.12, h * 0.60), c, 2.6)


## 木架上一张弩
func _ballista(c: Color, line: Color, w: float, h: float) -> void:
	# 底座
	draw_rect(Rect2(w * 0.32, h * 0.70, w * 0.36, h * 0.18), Color(0.34, 0.25, 0.16), true)
	# 弩臂
	draw_line(Vector2(w * 0.14, h * 0.42), Vector2(w * 0.86, h * 0.42), c, 4.0)
	# 弦
	draw_line(Vector2(w * 0.14, h * 0.42), Vector2(w * 0.50, h * 0.20), line, 1.8)
	draw_line(Vector2(w * 0.86, h * 0.42), Vector2(w * 0.50, h * 0.20), line, 1.8)
	# 箭
	draw_line(Vector2(w * 0.50, h * 0.20), Vector2(w * 0.50, h * 0.70), c, 3.0)
	draw_colored_polygon(PackedVector2Array([
		Vector2(w * 0.50, h * 0.12), Vector2(w * 0.58, h * 0.28),
		Vector2(w * 0.42, h * 0.28)]), Color(0.70, 0.72, 0.74))


## 地上一卷干草
func _bedroll(c: Color, line: Color, w: float, h: float) -> void:
	draw_rect(Rect2(w * 0.14, h * 0.46, w * 0.72, h * 0.34), c, true)
	draw_line(Vector2(w * 0.14, h * 0.46), Vector2(w * 0.86, h * 0.46), line, 2.0)
	draw_line(Vector2(w * 0.14, h * 0.80), Vector2(w * 0.86, h * 0.80), line, 2.0)
	# 卷起来的那一头
	draw_arc(Vector2(w * 0.82, h * 0.63), h * 0.17, -PI * 0.5, PI * 0.5, 12, line, 2.0)
	# 几根草
	for k in range(3):
		var x := w * (0.24 + 0.16 * float(k))
		draw_line(Vector2(x, h * 0.52), Vector2(x + w * 0.05, h * 0.74), c.lightened(0.25), 1.6)


## 一只开着的工具箱
func _toolbox(c: Color, line: Color, w: float, h: float) -> void:
	draw_rect(Rect2(w * 0.16, h * 0.50, w * 0.68, h * 0.34), c, true)
	draw_line(Vector2(w * 0.16, h * 0.50), Vector2(w * 0.84, h * 0.50), line, 2.0)
	draw_line(Vector2(w * 0.16, h * 0.84), Vector2(w * 0.84, h * 0.84), line, 2.0)
	# 翻起来的盖
	draw_line(Vector2(w * 0.16, h * 0.50), Vector2(w * 0.26, h * 0.16), line, 2.4)
	draw_line(Vector2(w * 0.84, h * 0.50), Vector2(w * 0.74, h * 0.16), line, 2.4)
	draw_line(Vector2(w * 0.26, h * 0.16), Vector2(w * 0.74, h * 0.16), line, 2.4)
	# 箱盖里露出的零碎
	draw_arc(Vector2(w * 0.40, h * 0.46), w * 0.09, 0.0, TAU, 10, c.lightened(0.30), 2.0)
	draw_line(Vector2(w * 0.58, h * 0.48), Vector2(w * 0.70, h * 0.30), c.lightened(0.30), 2.4)


## 一整块铁皮门板
func _irongate(c: Color, line: Color, w: float, h: float) -> void:
	draw_rect(Rect2(w * 0.26, h * 0.10, w * 0.48, h * 0.78), c, true)
	draw_line(Vector2(w * 0.26, h * 0.10), Vector2(w * 0.74, h * 0.88), line, 1.6)
	draw_line(Vector2(w * 0.74, h * 0.10), Vector2(w * 0.26, h * 0.88), line, 1.6)
	# 铰链
	draw_rect(Rect2(w * 0.20, h * 0.22, w * 0.12, h * 0.10), line, true)
	draw_rect(Rect2(w * 0.20, h * 0.66, w * 0.12, h * 0.10), line, true)


## 埋在土里的一颗雷
func _firemine(c: Color, line: Color, w: float, h: float) -> void:
	# 土
	draw_rect(Rect2(w * 0.08, h * 0.62, w * 0.84, h * 0.26), Color(0.20, 0.16, 0.12, 0.9), true)
	# 雷顶
	draw_arc(Vector2(w * 0.50, h * 0.62), w * 0.22, PI, TAU, 14, c, 3.0)
	draw_line(Vector2(w * 0.28, h * 0.62), Vector2(w * 0.72, h * 0.62), c, 3.0)
	# 引信
	draw_line(Vector2(w * 0.50, h * 0.40), Vector2(w * 0.62, h * 0.22), c.lightened(0.25), 2.2)
	# 火星
	draw_circle(Vector2(w * 0.63, h * 0.20), w * 0.05, Color(1.0, 0.80, 0.42))


## 一把斧子砍在树桩上
func _chop(c: Color, line: Color, w: float, h: float) -> void:
	# 树桩
	draw_rect(Rect2(w * 0.12, h * 0.62, w * 0.34, h * 0.26), Color(0.34, 0.25, 0.16), true)
	draw_line(Vector2(w * 0.12, h * 0.62), Vector2(w * 0.46, h * 0.62), line, 2.0)
	# 斧柄
	draw_line(Vector2(w * 0.34, h * 0.56), Vector2(w * 0.76, h * 0.18), line, 3.0)
	# 斧刃
	draw_colored_polygon(PackedVector2Array([
		Vector2(w * 0.72, h * 0.08), Vector2(w * 0.90, h * 0.20),
		Vector2(w * 0.68, h * 0.34)]), c)
	# 木屑
	draw_line(Vector2(w * 0.52, h * 0.48), Vector2(w * 0.58, h * 0.36), c.lightened(0.3), 2.0)
	draw_line(Vector2(w * 0.58, h * 0.54), Vector2(w * 0.66, h * 0.46), c.lightened(0.3), 2.0)


## 一堆拆开的锈铁
func _salvage(c: Color, line: Color, w: float, h: float) -> void:
	draw_rect(Rect2(w * 0.10, h * 0.70, w * 0.80, h * 0.18), Color(0.24, 0.19, 0.14, 0.9), true)
	# 几块弯铁
	draw_line(Vector2(w * 0.16, h * 0.70), Vector2(w * 0.40, h * 0.36), c, 5.0)
	draw_line(Vector2(w * 0.40, h * 0.36), Vector2(w * 0.64, h * 0.62), c, 5.0)
	draw_line(Vector2(w * 0.58, h * 0.70), Vector2(w * 0.82, h * 0.44), c.lightened(0.18), 4.0)
	# 螺母
	draw_arc(Vector2(w * 0.30, h * 0.58), w * 0.08, 0.0, TAU, 10, line, 2.0)


## 翻箱倒柜：一只开了盖的箱子
func _loot(c: Color, line: Color, w: float, h: float) -> void:
	# 箱体
	draw_rect(Rect2(w * 0.22, h * 0.52, w * 0.56, h * 0.32), Color(0.40, 0.30, 0.19), true)
	draw_line(Vector2(w * 0.22, h * 0.52), Vector2(w * 0.78, h * 0.52), line, 2.0)
	# 翻起来的盖
	draw_line(Vector2(w * 0.22, h * 0.52), Vector2(w * 0.30, h * 0.20), line, 2.4)
	draw_line(Vector2(w * 0.78, h * 0.52), Vector2(w * 0.70, h * 0.20), line, 2.4)
	draw_line(Vector2(w * 0.30, h * 0.20), Vector2(w * 0.70, h * 0.20), line, 2.4)
	# 翻出来的东西：一枚发亮的齿轮
	draw_arc(Vector2(w * 0.50, h * 0.46), w * 0.13, 0.0, TAU, 14, c, 2.6)
	for k in range(6):
		var a := TAU * float(k) / 6.0
		draw_circle(Vector2(w * 0.50 + cos(a) * w * 0.13, h * 0.46 + sin(a) * w * 0.13), w * 0.035, c)
