extends Node3D

const HouseModel := preload("res://house_model.gd")

## 房子编辑器 —— 3D 搭积木版
##
## 一个方块 = 10cm × 10cm。地面网格就是 10cm 一格。
## 没有自动生成的外圈砖 —— 外围也是自己一块块搭的。
##
## 操作：
##   左键 = 放一块（砖/地板）；拖动可以连着放
##   右键单击 = 拆一块；右键拖 = 转视角
##   砖工具：点一下放一块 10cm 小砖，按住不放可以连着铺
##   门/窗：点砖块上那一格，放上去
##   中键拖 / WASD = 平移　Q/E = 转　滚轮 = 缩放　1~6 = 换工具
##
## 格式跟 godot_demo/sim.gd 的 _custom_ok / _carve_custom 完全一致：
## 导出的 JSON 覆盖 godot_demo/custom_houses.json，游戏直接读。

const CELL := 0.1              ## 一个方块 10cm × 10cm
const HOUSE_H := 1.8           # 砖高 1.8 米（跟 tune.json 的 map.house_h 一致）
## 砖缝。留出缝才看得出是**一块块砖砌起来的**，不是一根光板墙。
const BRICK_GAP := 0.004       # 4mm
const BRICK_COURSES := 18      # 1.8 米高 = 18 层 10cm 的小砖
const BRICK_COURSE_H := (HOUSE_H - (BRICK_COURSES - 1) * BRICK_GAP) / BRICK_COURSES
const BRICK_STEP := BRICK_COURSE_H + BRICK_GAP
const WALL_MAT := "#8a6d4e"    # 砖色（obs.building）
const INNER_MAT := "#7b6249"   # 旧内墙色（现在砖就一种，基本不用）
const WIN_MAT := "#7d94a3"     # 玻璃色（obs.window）
const FLOOR_A := "#4e3d28"     # 木地板（ground.floor）
const FLOOR_B := "#443526"     # 木地板另一种（ground.floor2）
const GROUND_MAT := "#4a3b2a"  # 院子地（ground.yard）
const PLOT_A := "#4e3e2c"
const PLOT_B := "#443623"
const GRID_MAT := "#9b8560"   # 1 米主线
const GRID2_MAT := "#6a5940"  # 10cm 细线
const HOVER_COL := "#8fe8ff"  # 跟着鼠标走的那个方块
const SEL_COL := "#ffd24a"    # 框选范围
const PREVIEW_MAT := "#8ee39a"
const MARK_MAT := "#ffd24a"

const TOOLS := ["brick", "door", "win", "floor", "erase", "room"]
const TOOL_NAMES := ["砖", "门", "窗", "地板", "擦掉", "房间"]

# ── 尺寸标注 + 拖拽手柄 ──────────────────────────────────────
# 数字不放在左面板（挤成一堆看不清「哪个是哪个」），
# 而是贴着地块的**边**在 3D 里飘着：南边＝宽，东边＝深，角上＝高。
const DIM_COL := "#f2ca7e"      # 尺寸线 / 数字（金）
const HANDLE_COL := "#ffd24a"   # 拖拽手柄（金）
const HANDLE_HOT := "#8fe8ff"   # 指到手柄上时（跟鼠标幽灵块同一个青）
const HANDLE_PX := 16.0         # 判断「抓到边了」的像素阈值
const HANDLE_GAP := 0.30        # 手柄离地块边多远（米）
const HANDLE_W := 0.30          # 手柄多宽（米）—— 太细缩远了看不见
const DIM_GAP := 0.46           # 数字离地块边多远（米）

# ── 状态 ────────────────────────────────────────────────────
var model: HouseModel
var tool := "brick"
var room_name := "堂屋"

var dragging := false
var drag_a := Vector2i.ZERO
var drag_b := Vector2i.ZERO
var anchor := Vector2i(-999, -999)   # 旧的「点 a 点→点 b 点」留的（已不用）
var _painting := false               # 按住刷方块
var _paint_last := Vector2i(-999, -999)   # 上一次铺到哪一格（用来补中间的缝）
var pointer := Vector2.ZERO

# ── 鼠标方块 + 框选取蓝图 ──
var mm_hover: MultiMeshInstance3D        # 跟着鼠标走的幽灵方块
var mm_hover_plate: MultiMeshInstance3D  # 地面上那格落点
var mm_sel: MultiMeshInstance3D          # 框选范围
var _hover_cell := Vector2i(-999, -999)  # 鼠标现在指着哪一格
var _hover_on := false
var _sel_mode := false                   # 框选取蓝图模式
var _sel_a := Vector2i(-999, -999)
var _sel_b := Vector2i(-999, -999)
var _sel_dragging := false
var _bp_export_one := -1                 # 导出单个蓝图时用（-1 = 导出整库）

var _cam_yaw := 0.0
var _cam_pitch := 1.25
var _cam_dist := 60.0
var _cam_target := Vector3.ZERO

# ── 蓝图 ────────────────────────────────────────────────────
var blueprints: Array[Dictionary] = []

# ── 节点 ────────────────────────────────────────────────────
var cam: Camera3D
var house_root: Node3D
var label_root: Node3D

var mm_plot_a: MultiMeshInstance3D
var mm_plot_b: MultiMeshInstance3D
var mm_grid1x: MultiMeshInstance3D      # 1 米主线（横）
var mm_grid1z: MultiMeshInstance3D      # 1 米主线（竖）
var mm_grid2x: MultiMeshInstance3D      # 10cm 细线（横）
var mm_grid2z: MultiMeshInstance3D      # 10cm 细线（竖）
var mm_outer: MultiMeshInstance3D
var mm_inner: MultiMeshInstance3D
var mm_win_sill: MultiMeshInstance3D
var mm_win_glass: MultiMeshInstance3D
var mm_door: MultiMeshInstance3D
var mm_floor_a: MultiMeshInstance3D
var mm_floor_b: MultiMeshInstance3D
var mm_pv_wall: MultiMeshInstance3D
var mm_pv_floor: MultiMeshInstance3D
var mm_pv_mark: MultiMeshInstance3D

# ── 尺寸标注 / 手柄（各自一套节点，跟房间标签分开，互不干扰）──
var dim_root: Node3D
var mm_dim_line: MultiMeshInstance3D    # 边上的尺寸线 + 端头小竖杠
var mm_handle: MultiMeshInstance3D      # 边手柄 + 四角方块
var lbl_dim_w: Label3D                  # 南边：宽
var lbl_dim_d: Label3D                  # 东边：深
var lbl_dim_h: Label3D                  # 角上：高
var _hdrag := ""                        # "" / "w" / "d" / "wd"（正在拖哪个手柄）
var _hover_handle := ""                 # 鼠标现在压着哪个手柄
var _dim_scale_for := -1.0               # 尺寸数字上一次按哪个 cam.size 算的

var wall_body: StaticBody3D

var ui: CanvasLayer
var side: PanelContainer
var json_text: TextEdit
var stat_txt: Label
var msg_txt: Label
var tool_buttons: Array[Button] = []
var room_rows: VBoxContainer
var bp_rows: VBoxContainer
var name_in: LineEdit
var bp_name_in: LineEdit
var main_chk: CheckBox

var fd_open: FileDialog
var fd_save: FileDialog
var fd_bp_open: FileDialog
var fd_bp_save: FileDialog

# 调试：--demo 摆个示例房子，--shot=秒 --shot-to=路径 截图
var _demo := false
var _export := false
var _autodrag := false
var _autobp := false
var _autosel := false
var _shot_at := -1.0
var _shot_out := "user://shot.png"
var _hover_at := Vector2i(-999, -999)
var _cam_at := Vector2i(-999, -999)
var _t := 0.0
var _zoom := 0.0

var _auto_stage := 0
var _auto_bp_stage := 0
var _auto_bp_ok := true
var _auto_bp_n0 := 0
var _auto_sel_stage := 0
var _auto_sel_ok := true
var _auto_sel_n0 := 0
var _autodim := false
var _adim_stage := 0
var _adim_ok := true
var _adim_w0 := 0
var _adim_h0 := 0
var _auto_from := Vector2.ZERO
var _auto_to := Vector2.ZERO
var _ok := true
var _yaw0 := 0.0


# ══════════════════════════════════════════════════════════════
#  启动
# ══════════════════════════════════════════════════════════════

func _ready() -> void:
	_parse_args()
	model = HouseModel.new(130, 110)
	if _demo:
		_build_demo()
	_build_world()
	_build_ui()
	_load_blueprints()
	_rebuild()
	_refresh_json()
	_refresh_rooms()
	_refresh_blueprints()
	_refresh_stats()
	_set_tool("brick")
	_msg("一个方块 10cm。左键放一块，拖动可以连着放")
	# 一开始别让输入框抢焦点 —— 抢了的话 WASD / Q E 全被吃掉，镜头就动不了
	get_viewport().gui_release_focus()
	# 调试：把「鼠标」放到某一格上，好把跟随鼠标的方块拍进截图
	if _hover_at.x > -100:
		pointer = _screen_of(_cell_pos(_hover_at.x, _hover_at.y))
	# 调试：把镜头对准某一格，好拍特写
	if _cam_at.x > -100:
		_cam_target = _cell_pos(_cam_at.x, _cam_at.y)
		_update_cam()
	if _export:
		_save_to_game()
		print("[export] ", _game_json_path())
		get_tree().quit()
	if _autodrag:
		_set_tool("brick")
		_auto_from = _screen_of(_cell_pos(20, 20))
		_auto_to = _screen_of(_cell_pos(20, 60))
		_auto_stage = 1
	if _autobp:
		_auto_bp_stage = 1
	if _autosel:
		_auto_sel_stage = 1
	if _autodim:
		_adim_stage = 1


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		var s := str(a)
		if s == "--demo":
			_demo = true
		elif s == "--export":
			_export = true
		elif s == "--autodrag":
			_autodrag = true
		elif s == "--autobp":
			_autobp = true
		elif s == "--autosel":
			_autosel = true
		elif s == "--autodim":
			_autodim = true
		elif s.begins_with("--yaw="):
			_cam_yaw = deg_to_rad(float(s.substr(6)))
		elif s.begins_with("--pitch="):
			_cam_pitch = float(s.substr(8))
		elif s.begins_with("--zoom="):
			_zoom = float(s.substr(7))
		elif s.begins_with("--shot="):
			_shot_at = float(s.substr(7))
		elif s.begins_with("--shot-to="):
			_shot_out = str(s.substr(10))
		elif s.begins_with("--hover="):
			# 调试：把「鼠标」放到某一格上，好把跟随鼠标的方块拍进截图
			var hp := s.substr(8).split(",")
			if hp.size() >= 2:
				_hover_at = Vector2i(int(hp[0]), int(hp[1]))
		elif s.begins_with("--cam="):
			# 调试：把镜头对准某一格（好拍某一处的特写）
			var cp := s.substr(6).split(",")
			if cp.size() >= 2:
				_cam_at = Vector2i(int(cp[0]), int(cp[1]))


## 演示房子 —— 13 米 × 11 米，砖厚 10cm，三间屋。
func _build_demo() -> void:
	model.title = "示例·三间房"
	model.is_main = true
	model.resize(130, 110)
	# 地板：整块铺上
	for y in range(1, 109):
		for x in range(1, 129):
			model.cells[y][x] = HouseModel.FLOOR
	# 外围一圈砖（10cm 厚）
	for x in model.w:
		model.set_cell(x, 0, HouseModel.EDGE)
		model.set_cell(x, model.h - 1, HouseModel.EDGE)
	for y in model.h:
		model.set_cell(0, y, HouseModel.EDGE)
		model.set_cell(model.w - 1, y, HouseModel.EDGE)
	# 两道内墙（也是砖 —— 就一种砖，不分内外墙）
	for y in range(1, 109):
		model.set_cell(43, y, HouseModel.EDGE)
		model.set_cell(86, y, HouseModel.EDGE)
	# 门
	model.set_cell(43, 55, HouseModel.DOOR)
	model.set_cell(86, 40, HouseModel.DOOR)
	model.set_cell(65, 109, HouseModel.DOOR)
	# 窗
	for wx in [16, 30, 72, 100, 114]:
		model.set_cell(wx, 0, HouseModel.WIN)
	for wy in [20, 44, 68, 92]:
		model.set_cell(0, wy, HouseModel.WIN)
		model.set_cell(129, wy, HouseModel.WIN)
	# 房间名
	model.add_room("堂屋", 1, 1, 42, 108)
	model.add_room("东卧", 44, 1, 42, 108)
	model.add_room("西屋", 87, 1, 42, 108)


# ══════════════════════════════════════════════════════════════
#  场景
# ══════════════════════════════════════════════════════════════

func _build_world() -> void:
	# 白天那套光，跟游戏里一致（sky.day）
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#b3c0c8")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#9fb0c0")
	env.ambient_light_energy = 1.8
	env.fog_enabled = true
	env.fog_light_color = Color("#b3c0c8")
	env.fog_density = 0.0045
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color("#fff6e4")
	sun.light_energy = 1.3
	sun.rotation_degrees = Vector3(-58.0, 34.0, 0.0)
	sun.shadow_enabled = true
	add_child(sun)

	house_root = Node3D.new()
	add_child(house_root)
	label_root = Node3D.new()
	add_child(label_root)
	# 尺寸标注单独一个根 —— 房间名重建时（_rebuild_labels）不会把它一起清掉
	dim_root = Node3D.new()
	add_child(dim_root)

	cam = Camera3D.new()
	# 正交相机 —— 格子得是方的，不然拖着拖着自己都看不懂拖到哪儿了
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 15.0
	cam.near = 0.5
	cam.far = 400.0
	add_child(cam)
	if _zoom > 0.0:
		cam.size = _zoom
	_update_cam()

	# 地块（10cm 一格的棋盘）+ 网格线
	mm_plot_a = _mk_mm(_quad(CELL), PLOT_A)
	mm_plot_b = _mk_mm(_quad(CELL), PLOT_B)
	# 网格线是**长条**，不是小方块 —— 一格一格的短线拼起来会看出接缝。
	# 网格线的长度跟地块大小有关，_rebuild() 里按当前尺寸重做网格。
	mm_grid1x = _mk_mm(_quad(0.04), GRID_MAT)
	mm_grid1z = _mk_mm(_quad(0.04), GRID_MAT)
	mm_grid2x = _mk_mm(_quad(0.009), GRID2_MAT)
	mm_grid2z = _mk_mm(_quad(0.009), GRID2_MAT)
	# 各类模型 —— 每个 MultiMesh 一份独立网格（BoxMesh 是共享资源，不能共用）
	mm_outer = _mk_mm(_box(Vector3(CELL - BRICK_GAP, BRICK_COURSE_H, CELL - BRICK_GAP)), WALL_MAT)
	mm_inner = _mk_mm(_box(Vector3(CELL - BRICK_GAP, BRICK_COURSE_H, CELL - BRICK_GAP)), INNER_MAT)
	mm_win_sill = _mk_mm(_box(Vector3(CELL, 0.62, CELL)), WALL_MAT)
	mm_win_glass = _mk_mm(_box(Vector3(CELL, 1.18, CELL)), WIN_MAT)
	mm_door = _mk_mm(_door_mesh(), WALL_MAT)
	mm_floor_a = _mk_mm(_box(Vector3(CELL, 0.06, CELL)), FLOOR_A)
	mm_floor_b = _mk_mm(_box(Vector3(CELL, 0.06, CELL)), FLOOR_B)
	mm_pv_wall = _mk_mm(_box(Vector3(CELL, HOUSE_H, CELL)), PREVIEW_MAT, true)
	mm_pv_floor = _mk_mm(_box(Vector3(CELL, 0.08, CELL)), PREVIEW_MAT, true)
	mm_pv_mark = _mk_mm(_box(Vector3(CELL, HOUSE_H, CELL)), MARK_MAT, true)
	# 跟着鼠标走的方块（幽灵块）+ 地面上那一小片落点 + 框选范围
	mm_hover = _mk_mm_alpha(_box(Vector3(CELL, HOUSE_H, CELL)), HOVER_COL, 0.30)
	mm_hover_plate = _mk_mm_alpha(_box(Vector3(CELL * 0.98, 0.02, CELL * 0.98)), HOVER_COL, 0.65)
	mm_sel = _mk_mm_alpha(_box(Vector3(1.0, 0.02, 1.0)), SEL_COL, 0.40)

	# 尺寸线和拖拽手柄。
	# 网格是一个**单位立方体**，长度靠 Transform3D 的缩放给 ——
	# 不然每改一次尺寸都要重新 new 一堆 BoxMesh。
	# 层高：先压在地块上方一点（0.25），不然会被地面棋盘挡住看不见。
	mm_dim_line = _mk_mm_alpha(_box(Vector3(1.0, 1.0, 1.0)), DIM_COL, 0.95)
	mm_dim_line.position.y = 0.25
	mm_handle = _mk_mm_alpha(_box(Vector3(1.0, 1.0, 1.0)), HANDLE_COL, 0.50)
	mm_handle.position.y = 0.25
	lbl_dim_w = _mk_dim_label()
	lbl_dim_d = _mk_dim_label()
	lbl_dim_h = _mk_dim_label()

	# 砖块的碰撞体 —— 门/窗工具要靠它点中砖
	wall_body = StaticBody3D.new()
	wall_body.collision_layer = 2
	wall_body.collision_mask = 0
	add_child(wall_body)


func _box(sz: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = sz
	return b


func _quad(sz: float) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(sz, sz)
	q.orientation = PlaneMesh.FACE_Y
	return q


## 躺平的长方形 —— 网格线用这种，才是一条线而不是一堆小方块
func _quad_rect(w: float, l: float) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(w, l)
	q.orientation = PlaneMesh.FACE_Y
	return q


## 门框：两根立柱 + 一根过梁，中间留个口子。整体是 10cm 宽的。
func _door_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for spec in [[-0.035, 0.90, 0.03, 1.80, 0.10],
				 [0.035, 0.90, 0.03, 1.80, 0.10],
				 [0.0, 1.70, 0.10, 0.18, 0.10]]:
		var b := BoxMesh.new()
		b.size = Vector3(float(spec[2]), float(spec[3]), float(spec[4]))
		st.append_from(b, 0, Transform3D(Basis(), Vector3(float(spec[0]), float(spec[1]), 0.0)))
	return st.commit()


func _mk_mm(mesh: Mesh, col: String, transp: bool = false) -> MultiMeshInstance3D:
	var mm := MultiMeshInstance3D.new()
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col)
	if transp:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color.a = 0.42
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mm.material_override = m
	var ms := MultiMesh.new()
	ms.transform_format = MultiMesh.TRANSFORM_3D
	ms.mesh = mesh
	ms.instance_count = 0
	mm.multimesh = ms
	house_root.add_child(mm)
	return mm


## 半透明的 MultiMesh —— 鼠标方块、框选范围用这种。
## alpha 自己给 —— 幽灵块要很淡，落点那块要很实，_mk_mm 的 0.42 不够用。
func _mk_mm_alpha(mesh: Mesh, col: String, alpha: float) -> MultiMeshInstance3D:
	var mm := MultiMeshInstance3D.new()
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col)
	m.albedo_color.a = alpha
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mm.material_override = m
	var ms := MultiMesh.new()
	ms.transform_format = MultiMesh.TRANSFORM_3D
	ms.mesh = mesh
	ms.instance_count = 0
	mm.multimesh = ms
	house_root.add_child(mm)
	return mm


## 尺寸数字。跟房间名一样挂 billboard（永远朝着镜头），
## 但颜色是金的、优先级更高 —— 它得压在房间名上面，不能被盖住。
func _mk_dim_label() -> Label3D:
	var l := Label3D.new()
	l.font_size = 56
	l.pixel_size = 0.0075   # 真正的值由 _dim_scale_tick() 按相机高度改
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.render_priority = 8
	l.outline_size = 14
	l.modulate = Color(DIM_COL)
	l.outline_modulate = Color(0.10, 0.08, 0.05)
	dim_root.add_child(l)
	return l


## 一块「按尺寸拉长的方块」——
## 尺寸线、手柄、刻度全用它：单位立方体 + 缩放，不用一个个建 BoxMesh。
func _strip(pos: Vector3, size: Vector3) -> Transform3D:
	return Transform3D(Basis().scaled(size), pos)


# ══════════════════════════════════════════════════════════════
#  坐标换算
# ══════════════════════════════════════════════════════════════

## 格子 (x,y) 的中心在世界里的位置。房子以原点为中心。
func _cell_pos(x: int, y: int) -> Vector3:
	return Vector3((float(x) - model.w * 0.5 + 0.5) * CELL, 0.0,
			(float(y) - model.h * 0.5 + 0.5) * CELL)


func _cell_of(p: Vector3) -> Vector2i:
	return Vector2i(int(floor(p.x / CELL + model.w * 0.5)),
			int(floor(p.z / CELL + model.h * 0.5)))


## 鼠标射线打在哪儿。
## prefer_wall = true 时先打砖（点门/窗/擦要的是砖那一格）。
func _pick(mp: Vector2, prefer_wall: bool) -> Vector2i:
	var from := cam.project_ray_origin(mp)
	var dir := cam.project_ray_normal(mp)
	if prefer_wall:
		var sp := get_world_3d().direct_space_state
		var q := PhysicsRayQueryParameters3D.create(from, from + dir * 500.0)
		q.collision_mask = 2
		q.collide_with_areas = false
		var hit := sp.intersect_ray(q)
		if not hit.is_empty():
			var body := hit["collider"] as Node
			if body != null and body.has_meta("shapes"):
				var si := int(hit["shape"])
				var lst: Array = body.get_meta("shapes")
				if si >= 0 and si < lst.size():
					return lst[si] as Vector2i
	if absf(dir.y) < 0.0001:
		return Vector2i(-999, -999)
	var t := -from.y / dir.y
	if t < 0.0:
		return Vector2i(-999, -999)
	return _cell_of(from + dir * t)


# ══════════════════════════════════════════════════════════════
#  重建画面
# ══════════════════════════════════════════════════════════════

func _rebuild() -> void:
	# 地块棋盘：10cm 一格，两种颜色交替 —— 一眼能数出几格
	var pa: Array[Transform3D] = []
	var pb: Array[Transform3D] = []
	for y in model.h:
		for x in model.w:
			var p := _cell_pos(x, y)
			if (x + y) % 2 == 0:
				pa.append(Transform3D(Basis(), p + Vector3(0, 0.004, 0)))
			else:
				pb.append(Transform3D(Basis(), p + Vector3(0, 0.004, 0)))
	_fill(mm_plot_a, pa)
	_fill(mm_plot_b, pb)

	# 网格线：10cm 细线 + 1 米主线
	#
	# 线是**长条**，不是一格一格的小方块 —— 小方块拼起来会看出接缝，
	# 而且缩远了就散成一堆点，看着不像网格。
	var pw := model.w * CELL
	var pd := model.h * CELL
	mm_grid1x.multimesh.mesh = _quad_rect(pw, 0.04)
	mm_grid1z.multimesh.mesh = _quad_rect(0.04, pd)
	mm_grid2x.multimesh.mesh = _quad_rect(pw, 0.009)
	mm_grid2z.multimesh.mesh = _quad_rect(0.009, pd)
	var g1x: Array[Transform3D] = []
	var g1z: Array[Transform3D] = []
	var g2x: Array[Transform3D] = []
	var g2z: Array[Transform3D] = []
	var nm := int(pw)
	for i in range(1, nm):
		g1x.append(Transform3D(Basis(), Vector3(0.0, 0.010, -pd * 0.5 + float(i))))
	for i in range(1, int(pd)):
		g1z.append(Transform3D(Basis(), Vector3(-pw * 0.5 + float(i), 0.010, 0.0)))
	var nc := int(round(pw / CELL))
	for i in range(1, nc):
		g2x.append(Transform3D(Basis(), Vector3(0.0, 0.008, -pd * 0.5 + float(i) * CELL)))
	for i in range(1, int(round(pd / CELL))):
		g2z.append(Transform3D(Basis(), Vector3(-pw * 0.5 + float(i) * CELL, 0.008, 0.0)))
	_fill(mm_grid1x, g1x)
	_fill(mm_grid1z, g1z)
	_fill(mm_grid2x, g2x)
	_fill(mm_grid2z, g2z)

	var outer: Array[Transform3D] = []
	var inner: Array[Transform3D] = []
	var sill: Array[Transform3D] = []
	var glass: Array[Transform3D] = []
	var doors: Array[Transform3D] = []
	var fa: Array[Transform3D] = []
	var fb: Array[Transform3D] = []

	for y in model.h:
		for x in model.w:
			var c := model.get_cell(x, y)
			var p := _cell_pos(x, y)
			match c:
				HouseModel.EDGE:
					outer.append_array(_brick_courses(p))
				HouseModel.INNER:
					inner.append_array(_brick_courses(p))
				HouseModel.DOOR:
					doors.append(Transform3D(Basis(), p))
				HouseModel.WIN:
					sill.append(Transform3D(Basis(), p + Vector3(0, 0.31, 0)))
					glass.append(Transform3D(Basis(), p + Vector3(0, 1.21, 0)))
				HouseModel.FLOOR:
					if (x + y) % 2 == 0:
						fa.append(Transform3D(Basis(), p + Vector3(0, 0.05, 0)))
					else:
						fb.append(Transform3D(Basis(), p + Vector3(0, 0.05, 0)))

	_fill(mm_outer, outer)
	_fill(mm_inner, inner)
	_fill(mm_win_sill, sill)
	_fill(mm_win_glass, glass)
	_fill(mm_door, doors)
	_fill(mm_floor_a, fa)
	_fill(mm_floor_b, fb)

	_rebuild_colliders()
	_rebuild_labels()
	_rebuild_dims()
	_clear_preview()


## 一根砖（10cm 见方、1.8 米高）画成**上下叠起来的小方块**。
##
## 不叠的话它就是一根光板墙 —— 看着像墙，不像砖。
## 叠成 18 层（每层 10cm），层与层之间留 4mm 缝，一眼就看出是砌起来的。
func _brick_courses(p: Vector3) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for k in BRICK_COURSES:
		out.append(Transform3D(Basis(),
				p + Vector3(0, float(k) * BRICK_STEP + BRICK_COURSE_H * 0.5, 0)))
	return out


func _fill(mm: MultiMeshInstance3D, items: Array[Transform3D]) -> void:
	var ms := mm.multimesh
	ms.instance_count = items.size()
	for i in items.size():
		ms.set_instance_transform(i, items[i])
	mm.visible = items.size() > 0


## 砖块的碰撞体 —— 门/窗工具要靠它点中砖。
## 一个 body 挂很多 shape（一个砖格一个），格坐标记在 meta 里。
func _rebuild_colliders() -> void:
	for c in wall_body.get_children():
		wall_body.remove_child(c)
		c.queue_free()
	var cells: Array = []
	for y in model.h:
		for x in model.w:
			if not model.is_solid_wall(x, y):
				continue
			cells.append(Vector2i(x, y))
			var cs := CollisionShape3D.new()
			var sh := BoxShape3D.new()
			sh.size = Vector3(CELL, HOUSE_H, CELL)
			cs.shape = sh
			cs.position = _cell_pos(x, y) + Vector3(0, HOUSE_H * 0.5, 0)
			wall_body.add_child(cs)
	wall_body.set_meta("shapes", cells)


## 房间名 —— 3D 标签飘在房间中间。
func _rebuild_labels() -> void:
	for c in label_root.get_children():
		c.queue_free()
	for r in model.rooms:
		var l := Label3D.new()
		l.text = String(r["name"])
		l.font_size = 64
		l.pixel_size = 0.006
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.render_priority = 4
		l.outline_size = 12
		l.modulate = Color(1, 0.96, 0.86)
		l.outline_modulate = Color(0.12, 0.10, 0.08)
		var cx := (float(r["x"]) + float(r["w"]) * 0.5) * CELL - model.w * 0.5 * CELL
		var cy := (float(r["y"]) + float(r["h"]) * 0.5) * CELL - model.h * 0.5 * CELL
		l.position = Vector3(cx, 1.1, cy)
		label_root.add_child(l)


## 地块的尺寸 —— 数字贴在**边上**，不堆在左侧面板里。
##
##   南边正中 → 宽（东西那条边有多长）
##   东边正中 → 深（南北那条边有多长）
##   东南角上 → 高（墙高 1.8 米，游戏里是固定的）
##
## 每条边外面还画一条尺寸线 + 两个端头小竖杠，像图纸上的标注。
## 手柄跟尺寸线分开画：线是给眼睛的，手柄是给手抓的。
func _rebuild_dims() -> void:
	var pw := model.mw()
	var pd := model.mh()
	var hw := pw * 0.5
	var hd := pd * 0.5

	# ── 数字（位置贴着边，billboard 永远朝向镜头）──
	#
	# 宽挂在**北边**（画面上方），深挂东边，高挂东北角 ——
	# 都在空白处。南边不放东西：那儿是画面最底，正对着窗口下沿，
	# 写字会被切掉一半；西南角又被左面板压着。
	lbl_dim_w.text = "宽 %.1f 米" % pw
	lbl_dim_w.position = Vector3(0.0, 0.0, -hd - DIM_GAP)
	lbl_dim_d.text = "深 %.1f 米" % pd
	lbl_dim_d.position = Vector3(hw + DIM_GAP + 0.55, 0.0, 0.0)
	lbl_dim_h.text = "高 %.1f 米" % HOUSE_H
	lbl_dim_h.position = Vector3(hw + DIM_GAP * 0.76 + 0.30, HOUSE_H * 0.62, -hd - DIM_GAP * 0.76)

	# ── 尺寸线 ──
	# 拿掉地块边缘 6cm 的偏移量：正好压在边上会跟地块的边走在一起，看不清是标注
	var line_off := DIM_GAP * 0.5
	var lines: Array[Transform3D] = []
	lines.append(_strip(Vector3(0.0, 0.0, -hd - line_off), Vector3(pw + 0.10, 0.012, 0.026)))
	lines.append(_strip(Vector3(hw + line_off, 0.0, 0.0), Vector3(0.026, 0.012, pd + 0.10)))
	# 端头小竖杠（图纸上的那种界限符号）
	for sx in [-1.0, 1.0]:
		lines.append(_strip(Vector3(sx * (hw + 0.05), 0.0, -hd - line_off), Vector3(0.026, 0.012, 0.20)))
	for sz in [-1.0, 1.0]:
		lines.append(_strip(Vector3(hw + line_off, 0.0, sz * (hd + 0.05)), Vector3(0.20, 0.012, 0.026)))
	# 高：东北角上立一根竖线
	lines.append(_strip(Vector3(hw + line_off, HOUSE_H * 0.5, -hd - line_off),
			Vector3(0.026, HOUSE_H, 0.026)))
	_fill(mm_dim_line, lines)

	# ── 手柄 ──
	# 四条边各一条（南/北＝改深，东/西＝改宽），四角一个方块（两个一起改）。
	# 全部放在地块**外面** —— 里面是放砖的地方，手柄不能抢那里的点击。
	var hs: Array[Transform3D] = []
	for sz in [-1.0, 1.0]:
		hs.append(_strip(Vector3(0.0, 0.0, sz * (hd + HANDLE_GAP)), Vector3(pw, 0.02, HANDLE_W)))
	for sx in [-1.0, 1.0]:
		hs.append(_strip(Vector3(sx * (hw + HANDLE_GAP), 0.0, 0.0), Vector3(HANDLE_W, 0.02, pd)))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			hs.append(_strip(Vector3(sx * (hw + HANDLE_GAP), 0.0, sz * (hd + HANDLE_GAP)),
					Vector3(HANDLE_W * 2.2, 0.024, HANDLE_W * 2.2)))
	_fill(mm_handle, hs)


# ══════════════════════════════════════════════════════════════
#  输入
#
#  交互按「我的世界」那套来：
#    左键 = 放一块（砖/地板），拖动可以连着放
#    砖 —— 点一下放一块，按住拖连着铺
#    门 / 窗 —— 点砖块上那一格，放上去
#    擦 —— 点一下擦掉（右键单击也行）
#    镜头 —— 右键拖 = 转（像我的世界），中键拖 = 平移，滚轮 = 缩放
# ══════════════════════════════════════════════════════════════

func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		pointer = mm.position
		# 正在拖地块的边 → 只干这一件事，别再把砖铺上去
		if _hdrag != "":
			_drag_dim(mm.position)
			return
		if _rmb_down:
			var d := mm.position - _rmb_last
			_rmb_last = mm.position
			_rmb_dist += d.length()
			if _rmb_dist > 4.0:
				_rmb_rot = true
				_cam_yaw -= d.x * 0.006
				_cam_pitch = clampf(_cam_pitch + d.y * 0.005, 0.30, 1.45)
				_update_cam()
			return
		if dragging:
			drag_b = _pick(mm.position, true)
			_update_preview()
		elif _sel_dragging:
			_sel_b = _pick(mm.position, false)
			_update_sel_preview()
		elif _painting:
			var fc := _pick(mm.position, false)
			if fc.x > -100 and fc != _paint_last:
				_paint_run(_paint_last, fc, _paint_kind())
				_paint_last = fc
		return

	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		# 在 3D 区域上按了鼠标 = 不在打字了。焦点还回去，
		# 不然 WASD / Q E 全被输入框吃掉，镜头就动不了。
		get_viewport().gui_release_focus()
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			cam.size = clampf(cam.size * 0.90, 3.0, 44.0)
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			cam.size = clampf(cam.size * 1.11, 3.0, 44.0)
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_press(mb.position)
			else:
				_release()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				_rmb_down = true
				_rmb_dist = 0.0
				_rmb_rot = false
				_rmb_last = mb.position
			else:
				_rmb_down = false
				if not _rmb_rot:
					_erase_at(mb.position)
				_rmb_rot = false
			return
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			if mb.pressed:
				_panning = true
			else:
				_panning = false
			return

	if ev is InputEventKey:
		var ke := ev as InputEventKey
		# 自己记按键状态，不用 Input.is_key_pressed ——
		# 那个只认真实键盘，合成事件喂不进去。
		_keys[ke.keycode] = ke.pressed
		if not ke.pressed or ke.echo:
			return
		if _typing():
			return
		match ke.keycode:
			KEY_1: _set_tool("brick")
			KEY_2: _set_tool("door")
			KEY_3: _set_tool("win")
			KEY_4: _set_tool("floor")
			KEY_5: _set_tool("erase")
			KEY_6: _set_tool("room")
			KEY_ESCAPE:
				dragging = false
				_painting = false
				anchor = Vector2i(-999, -999)
				_clear_preview()
				if _sel_mode:
					_cancel_select()
					_msg("不选了")


var _panning := false
var _pan_last := Vector2.ZERO
var _rmb_down := false
var _rmb_dist := 0.0
var _rmb_rot := false
var _rmb_last := Vector2.ZERO
var _keys := {}          # keycode -> 按下中


# ══════════════════════════════════════════════════════════════
#  鼠标方块（吸附）
# ══════════════════════════════════════════════════════════════

## 跟着鼠标走的那个方块 —— 吸到最近的一格，
## 让张老师一眼看出「点下去会放在这儿」。
##
## 吸的是**格子**，不是像素：射线打在地面上，取那一格。
## 门 / 窗 / 擦要的是砖那一格，所以这几个工具吸砖，其余吸地面。
func _update_hover() -> void:
	if _typing() or _panning or _rmb_down or _hdrag != "":
		_hide_hover()
		return
	var want_wall := tool == "door" or tool == "win" or tool == "erase"
	var c := _pick(pointer, want_wall)
	if c.x < -100 or not model.in_bounds(c.x, c.y):
		_hide_hover()
		return
	_hover_cell = c
	_hover_on = true
	var p := _cell_pos(c.x, c.y)
	var one: Array[Transform3D] = [Transform3D(Basis(), p + Vector3(0, HOUSE_H * 0.5, 0))]
	# 落点那一小片要浮在地板上面 —— 地板高 8cm，压在下面就看不见了
	var plate: Array[Transform3D] = [Transform3D(Basis(), p + Vector3(0, 0.10, 0))]
	_fill(mm_hover, one)
	_fill(mm_hover_plate, plate)


func _hide_hover() -> void:
	if not _hover_on:
		return
	_hover_on = false
	_hover_cell = Vector2i(-999, -999)
	var none: Array[Transform3D] = []
	_fill(mm_hover, none)
	_fill(mm_hover_plate, none)


# ══════════════════════════════════════════════════════════════
#  框选取蓝图
# ══════════════════════════════════════════════════════════════

## 点「框选存成蓝图」之后进来：拖着鼠标框一块，框到的就是蓝图。
func _begin_select() -> void:
	_sel_mode = true
	_sel_a = Vector2i(-999, -999)
	_sel_b = Vector2i(-999, -999)
	_sel_dragging = false
	_update_sel_preview()
	_msg("拖一个框 —— 框到哪儿，哪儿就是蓝图")


func _cancel_select() -> void:
	_sel_mode = false
	_sel_dragging = false
	_sel_a = Vector2i(-999, -999)
	_sel_b = Vector2i(-999, -999)
	var none: Array[Transform3D] = []
	_fill(mm_sel, none)


## 把框选的范围画出来
func _update_sel_preview() -> void:
	if _sel_a.x < -100 or _sel_b.x < -100:
		var none: Array[Transform3D] = []
		_fill(mm_sel, none)
		return
	var r := _sel_rect()
	if r.size.x <= 0 or r.size.y <= 0:
		var none2: Array[Transform3D] = []
		_fill(mm_sel, none2)
		return
	var c0 := _cell_pos(r.position.x, r.position.y)
	var c1 := _cell_pos(r.position.x + r.size.x - 1, r.position.y + r.size.y - 1)
	var mid := (c0 + c1) * 0.5
	var sz := Vector3(float(r.size.x) * CELL, 0.02, float(r.size.y) * CELL)
	mm_sel.multimesh.mesh = _box(sz)
	var one: Array[Transform3D] = [Transform3D(Basis(), mid + Vector3(0, 0.05, 0))]
	_fill(mm_sel, one)


func _sel_rect() -> Rect2i:
	var x0 := mini(_sel_a.x, _sel_b.x)
	var y0 := mini(_sel_a.y, _sel_b.y)
	var x1 := maxi(_sel_a.x, _sel_b.x)
	var y1 := maxi(_sel_a.y, _sel_b.y)
	return Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1)


## 框完了 → 这一块直接变成蓝图
func _do_select_blueprint() -> void:
	var r := _sel_rect()
	if r.size.x <= 0 or r.size.y <= 0:
		_msg("框里什么都没有 —— 先搭点东西")
		return
	var g: Array = []
	for y in range(r.size.y):
		var row := ""
		for x in range(r.size.x):
			row += model.get_cell(r.position.x + x, r.position.y + y)
		g.append(row)
	# 框里带的房间也带进蓝图（位置换成蓝自己里的）
	var rs: Array = []
	for rm in model.rooms:
		var rd: Dictionary = rm
		if int(rd["x"]) >= r.position.x and int(rd["y"]) >= r.position.y \
				and int(rd["x"]) + int(rd["w"]) <= r.position.x + r.size.x \
				and int(rd["y"]) + int(rd["h"]) <= r.position.y + r.size.y:
			rs.append({
				"name": String(rd["name"]),
				"x": int(rd["x"]) - r.position.x, "y": int(rd["y"]) - r.position.y,
				"w": int(rd["w"]), "h": int(rd["h"]),
			})
	var nm := bp_name_in.text.strip_edges()
	if nm == "":
		nm = "蓝图%d" % (blueprints.size() + 1)
	blueprints.append({
		"name": nm,
		"cell": CELL,
		"w": r.size.x, "h": r.size.y,
		"grid": g,
		"rooms": rs,
	})
	_save_blueprints()
	_refresh_blueprints()
	_cancel_select()
	_msg("蓝图「%s」框好了 —— %d×%d 格（%.1f×%.1f 米）" % [
		nm, r.size.x, r.size.y, float(r.size.x) * CELL, float(r.size.y) * CELL])


## 复制一个蓝图
func _do_copy_blueprint(i: int) -> void:
	if i < 0 or i >= blueprints.size():
		return
	var d: Dictionary = blueprints[i].duplicate(true)
	d["name"] = String(d.get("name", "蓝图")) + " 副本"
	blueprints.insert(i + 1, d)
	_save_blueprints()
	_refresh_blueprints()
	_msg("复制好了：%s" % String(d["name"]))


# ══════════════════════════════════════════════════════════════
#  拖地块的边改尺寸
#
#  为什么不用物理碰撞体：地块边是一条**线**，没有厚度。
#  给它挂个碰撞体要么太细抓不住，要么太粗，会挡住在边上放砖。
#  所以判定全在屏幕上做：把地块四条边投影成屏幕线段，
#  鼠标离哪条线 16 像素以内就算抓到了 —— 缩放多少都不会失手。
# ══════════════════════════════════════════════════════════════

## 鼠标射线打在地面（y=0）上的那一点。打不到就返回 INF。
func _ground_of(mp: Vector2) -> Vector3:
	var from := cam.project_ray_origin(mp)
	var dir := cam.project_ray_normal(mp)
	if absf(dir.y) < 0.0001:
		return Vector3(INF, 0.0, INF)
	var t := -from.y / dir.y
	if t < 0.0:
		return Vector3(INF, 0.0, INF)
	return from + dir * t


## 点到线段的最短距离（像素）
func _px_seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.0001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _edge_px(mp: Vector2, a: Vector3, b: Vector3) -> float:
	return _px_seg_dist(mp, cam.unproject_position(a), cam.unproject_position(b))


## 鼠标指着哪个手柄：
##   ""   没指着
##   "w"  改宽（抓的是东/西边）
##   "d"  改深（抓的是南/北边）
##   "wd" 角上（宽和深一起改）
func _handle_at(mp: Vector2) -> String:
	if cam == null:
		return ""
	var g := _ground_of(mp)
	if is_inf(g.x):
		return ""
	var hw := model.mw() * 0.5
	var hd := model.mh() * 0.5
	# 地块里面（往里超过 15cm）不认 —— 那是放砖的地方，手柄只在外面
	if absf(g.x) < hw - 0.15 and absf(g.z) < hd - 0.15:
		return ""
	# 四个角先判 —— 角上那个方块是**画在 (hw+GAP, hd+GAP)** 的，
	# 离地块的角本身还有 20cm。按边的线段去测会漏掉它
	# （点正好落在两根线段的延长线之间，谁都不算近），所以单独按点测。
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var cp := cam.unproject_position(
					Vector3(sx * (hw + HANDLE_GAP), 0.0, sz * (hd + HANDLE_GAP)))
			if mp.distance_to(cp) <= HANDLE_PX * 1.6:
				return "wd"
	var dw := minf(
			_edge_px(mp, Vector3(hw, 0.0, -hd), Vector3(hw, 0.0, hd)),
			_edge_px(mp, Vector3(-hw, 0.0, -hd), Vector3(-hw, 0.0, hd)))
	var dd := minf(
			_edge_px(mp, Vector3(-hw, 0.0, hd), Vector3(hw, 0.0, hd)),
			_edge_px(mp, Vector3(-hw, 0.0, -hd), Vector3(hw, 0.0, -hd)))
	var ok_w := dw <= HANDLE_PX
	var ok_d := dd <= HANDLE_PX
	if ok_w and ok_d:
		return "wd"
	if ok_w:
		return "w"
	if ok_d:
		return "d"
	return ""


## 拖着改。地块是以原点为中心的，所以「拖到哪儿」= 半宽 × 2。
## 吸附到 10cm（一格）—— 不然会出现 129.7 格这种数。
func _drag_dim(mp: Vector2) -> void:
	var g := _ground_of(mp)
	if is_inf(g.x):
		return
	var nw := model.w
	var nh := model.h
	if _hdrag.contains("w"):
		nw = clampi(roundi(absf(g.x) * 2.0 / CELL), 10, 400)
	if _hdrag.contains("d"):
		nh = clampi(roundi(absf(g.z) * 2.0 / CELL), 10, 400)
	if nw == model.w and nh == model.h:
		return
	model.resize(nw, nh)
	_rebuild()
	_refresh_json()
	_refresh_stats()
	_msg("地块 %.1f × %.1f 米 —— 松手就定" % [model.mw(), model.mh()])


## 鼠标压到手柄上时：手柄变青、光标变手型。不然没人知道那两条金线能拖。
## 尺寸数字的大小跟着相机高度走 —— 正交相机下同样的世界尺寸，
## 拉远了就变成一个点。所以 pixel_size 要按 cam.size 反着缩，
## 让它**在屏幕上永远一样大**（滚轮缩放时也一直在看那个数）。
func _dim_scale_tick() -> void:
	if cam == null or lbl_dim_w == null:
		return
	if is_equal_approx(cam.size, _dim_scale_for):
		return
	_dim_scale_for = cam.size
	var ps := cam.size * 0.0005
	lbl_dim_w.pixel_size = ps
	lbl_dim_d.pixel_size = ps
	lbl_dim_h.pixel_size = ps


func _dim_hover_tick() -> void:
	var h := ""
	if _hdrag == "" and not _typing() and not _panning and not _rmb_down:
		h = _handle_at(pointer)
	if h == _hover_handle:
		return
	_hover_handle = h
	var m := mm_handle.material_override as StandardMaterial3D
	if m != null:
		m.albedo_color = Color(HANDLE_HOT if h != "" else HANDLE_COL)
		m.albedo_color.a = 0.85 if h != "" else 0.50
	Input.set_default_cursor_shape(
			Input.CURSOR_POINTING_HAND if h != "" else Input.CURSOR_ARROW)


func _press(mp: Vector2) -> void:
	# 先看有没有抓到手柄 —— 手柄在地块外面，不会跟放砖抢地方
	if not _sel_mode:
		var hh := _handle_at(mp)
		if hh != "":
			_hdrag = hh
			_msg("拖吧 —— %s" % ("宽和深一起改" if hh == "wd" else
					("改宽" if hh == "w" else "改深")))
			return

	# 框选取蓝图的模式：左键拖一个框
	if _sel_mode:
		var sc := _pick(mp, false)
		if sc.x < -100:
			return
		_sel_a = sc
		_sel_b = sc
		_sel_dragging = true
		_update_sel_preview()
		return
	match tool:
		"brick":
			# 砖 —— 点一下放一块 10cm 的小砖块，按住不放可以连着铺
			var bc := _pick(mp, false)
			if bc.x > -100:
				_painting = true
				_paint_last = bc
				_paint_run(bc, bc, HouseModel.EDGE)
		"door":
			var d := _pick(mp, true)
			if d.x > -100:
				_open(d, HouseModel.DOOR)
		"win":
			var d := _pick(mp, true)
			if d.x > -100:
				_open(d, HouseModel.WIN)
		"erase":
			_erase_at(mp)
		"room":
			var c := _pick(mp, true)
			if c.x > -100:
				dragging = true
				drag_a = c
				drag_b = c
				_update_preview()
		"floor":
			var fc := _pick(mp, false)
			if fc.x > -100:
				_painting = true
				_paint_last = fc
				_paint_run(fc, fc, HouseModel.FLOOR)


## 当前工具往地上放的是哪种方块
func _paint_kind() -> String:
	if tool == "floor":
		return HouseModel.FLOOR
	return HouseModel.EDGE


## 从 from 连到 to 铺方块 —— 中间跳过的格也补上。
##
## 光靠鼠标移动事件是不够的：鼠标一甩，事件之间能跨好几格，
## 不补中间就会留下一道缝。补齐才是「按住拖就连着放」。
func _paint_run(from: Vector2i, to: Vector2i, kind: String) -> void:
	if not model.in_bounds(to.x, to.y) or not model.in_bounds(from.x, from.y):
		return
	if model.stroke_line(from.x, from.y, to.x, to.y, kind) <= 0:
		return
	_rebuild()
	_refresh_json()
	_refresh_stats()


func _release() -> void:
	# 拖地块的边：松手就算定下来
	if _hdrag != "":
		_hdrag = ""
		_msg("地块好了 —— %.1f × %.1f 米（%d × %d 格）" % [
			model.mw(), model.mh(), model.w, model.h])
		return
	# 框选取蓝图：松手 → 这一块直接变成蓝图
	if _sel_dragging:
		_sel_dragging = false
		_do_select_blueprint()
		return
	if dragging:
		dragging = false
		var r := model.fill_room(drag_a.x, drag_a.y, drag_b.x, drag_b.y)
		if r.size.x >= 1 and r.size.y >= 1:
			for i in range(model.rooms.size() - 1, -1, -1):
				var rr: Dictionary = model.rooms[i]
				if int(rr["x"]) == r.position.x and int(rr["y"]) == r.position.y \
						and int(rr["w"]) == r.size.x and int(rr["h"]) == r.size.y:
					model.remove_room(i)
			model.add_room(room_name, r.position.x, r.position.y, r.size.x, r.size.y)
			_msg("房间「%s」好了 —— %d×%d（%.1f×%.1f 米）" % [
				room_name, r.size.x, r.size.y,
				float(r.size.x) * CELL, float(r.size.y) * CELL])
		_refresh_rooms()
		_clear_preview()
		_rebuild()
		_refresh_json()
		_refresh_stats()
		return
	if _painting:
		_painting = false


## 放一块（地板 / 砖块）。
func _paint(c: Vector2i, kind: String) -> void:
	if not model.in_bounds(c.x, c.y):
		return
	if model.get_cell(c.x, c.y) == kind:
		return
	model.set_cell(c.x, c.y, kind)
	_rebuild()
	_refresh_json()
	_refresh_stats()


## 砖上开门 / 开窗。
func _open(c: Vector2i, kind: String) -> void:
	if not model.in_bounds(c.x, c.y):
		return
	var cur := model.get_cell(c.x, c.y)
	if cur == HouseModel.DOOR or cur == HouseModel.WIN \
			or cur == HouseModel.INNER or cur == HouseModel.EDGE:
		model.set_cell(c.x, c.y, kind)
		_msg("开了%s" % ("一道门" if kind == HouseModel.DOOR else "一扇窗"))
		_rebuild()
		_refresh_json()
		_refresh_stats()


func _erase_at(mp: Vector2) -> void:
	var c := _pick(mp, true)
	if c.x < -100:
		return
	if not model.in_bounds(c.x, c.y):
		return
	model.erase_cell(c.x, c.y)
	_rebuild()
	_refresh_json()
	_refresh_stats()


# ══════════════════════════════════════════════════════════════
#  预览
# ══════════════════════════════════════════════════════════════

func _update_preview() -> void:
	_clear_preview()
	var bricks: Array[Transform3D] = []
	var floors: Array[Transform3D] = []
	var marks: Array[Transform3D] = []
	match tool:
		"room":
			var ax := mini(drag_a.x, drag_b.x)
			var bx := maxi(drag_a.x, drag_b.x)
			var ay := mini(drag_a.y, drag_b.y)
			var by := maxi(drag_a.y, drag_b.y)
			for y in range(ay, by + 1):
				for x in range(ax, bx + 1):
					if not model.in_bounds(x, y):
						continue
					var p := _cell_pos(x, y)
					if x == ax or x == bx or y == ay or y == by:
						bricks.append(Transform3D(Basis(), p + Vector3(0, HOUSE_H * 0.5, 0)))
					else:
						floors.append(Transform3D(Basis(), p + Vector3(0, 0.04, 0)))
		"brick":
			# 砖不用预览：鼠标那块的幽灵方块已经跟着手了。
			# （旧的「点 a 点 → 点 b 点画一道墙」已经去掉了 ——
			#  张老师说「我要的是十厘米乘十厘米的小砖块 而不是墙」。）
			pass
	_fill(mm_pv_wall, bricks)
	_fill(mm_pv_floor, floors)
	_fill(mm_pv_mark, marks)


func _clear_preview() -> void:
	var empty: Array[Transform3D] = []
	_fill(mm_pv_wall, empty)
	_fill(mm_pv_floor, empty)
	_fill(mm_pv_mark, empty)


# ══════════════════════════════════════════════════════════════
#  相机
# ══════════════════════════════════════════════════════════════

func _update_cam() -> void:
	var d := Vector3(sin(_cam_yaw) * cos(_cam_pitch), sin(_cam_pitch), cos(_cam_yaw) * cos(_cam_pitch))
	cam.position = _cam_target + d * _cam_dist
	cam.look_at(_cam_target, Vector3.UP)


func _typing() -> bool:
	var f := ui.get_viewport().gui_get_focus_owner()
	return f is LineEdit or f is TextEdit


func _process(delta: float) -> void:
	_t += delta
	if _autodrag and _auto_stage > 0:
		_auto_drag_tick()
	if _autobp and _auto_bp_stage > 0:
		_auto_bp_tick()
	if _autosel and _auto_sel_stage > 0:
		_auto_sel_tick()
	if _autodim and _adim_stage > 0:
		_auto_dim_tick()
	_update_hover()
	_dim_scale_tick()
	_dim_hover_tick()
	if _shot_at > 0.0 and _t >= _shot_at:
		_shot_at = -1.0
		var img := get_viewport().get_texture().get_image()
		img.save_png(_shot_out)
		print("[shot] ", _shot_out)
	if _typing():
		return
	if _panning:
		var mp := get_viewport().get_mouse_position()
		var d := (mp - _pan_last) * 0.02
		_pan_last = mp
		var fwd := Vector3(-sin(_cam_yaw), 0, -cos(_cam_yaw))
		var right := Vector3(cos(_cam_yaw), 0, -sin(_cam_yaw))
		_cam_target += right * d.x - fwd * d.y
		_update_cam()
		return
	var rot := 0.0
	if _keys.get(KEY_Q, false):
		rot += 1.9
	if _keys.get(KEY_E, false):
		rot -= 1.9
	if rot != 0.0:
		_cam_yaw += rot * delta
		_update_cam()
	var fwd := Vector3(-sin(_cam_yaw), 0, -cos(_cam_yaw))
	var right := Vector3(cos(_cam_yaw), 0, -sin(_cam_yaw))
	var pan := Vector3.ZERO
	if _keys.get(KEY_W, false) or _keys.get(KEY_UP, false):
		pan += fwd
	if _keys.get(KEY_S, false) or _keys.get(KEY_DOWN, false):
		pan -= fwd
	if _keys.get(KEY_A, false) or _keys.get(KEY_LEFT, false):
		pan -= right
	if _keys.get(KEY_D, false) or _keys.get(KEY_RIGHT, false):
		pan += right
	if pan.length_squared() > 0.0:
		_cam_target += pan.normalized() * 12.0 * delta
		_update_cam()


func _input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			_pan_last = mb.position


# ══════════════════════════════════════════════════════════════
#  界面
# ══════════════════════════════════════════════════════════════

func _build_ui() -> void:
	ui = CanvasLayer.new()
	add_child(ui)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(root)

	# ── 左侧面板 ──
	side = PanelContainer.new()
	side.anchor_left = 0.0
	side.anchor_top = 0.0
	side.anchor_right = 0.0
	side.anchor_bottom = 1.0
	side.offset_left = 0.0
	side.offset_top = 0.0
	side.offset_right = 320.0
	side.offset_bottom = 0.0
	root.add_child(side)

	var m := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + s, 12)
	side.add_child(m)

	# 面板内容比窗口高的时候得能滚 —— 不然底下的统计栏被切掉
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	m.add_child(scroll)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 8)
	scroll.add_child(vb)

	var title := Label.new()
	title.text = "房子编辑器"
	title.add_theme_font_size_override("font_size", 20)
	vb.add_child(title)
	var sub := Label.new()
	sub.text = "3D 搭积木 · 一个方块 10cm · 盖完存进游戏"
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.72, 0.76, 0.82))
	vb.add_child(sub)

	# 工具
	vb.add_child(_grp_title("工具"))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	vb.add_child(grid)
	for i in TOOLS.size():
		var b := Button.new()
		b.text = TOOL_NAMES[i]
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(92, 30)
		b.pressed.connect(_set_tool.bind(TOOLS[i]))
		grid.add_child(b)
		tool_buttons.append(b)

	var hint := Label.new()
	hint.text = "砖：点一下放一块 10cm 小砖，按住拖连着铺\n门/窗：点砖块上那一格放上去\n右键单击 = 擦　右键拖 = 转视角\n中键拖 / WASD = 平移　Q/E = 转\n滚轮 = 缩放　1~6 = 换工具"
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.66, 0.70, 0.76))
	vb.add_child(hint)

	# 地块尺寸
	#
	# 这里**不放数字输入框**了 —— 宽/深/高三个数现在飘在地块的边上
	# （南边＝宽，东边＝深，角上＝高）。挤在面板里那三格，
	# 看着像三个并排的框，谁也说不清哪个对应哪条边。
	vb.add_child(_grp_title("地块尺寸"))
	var dh := Label.new()
	dh.text = "数字在地块边上（上面那条＝宽，右边那条＝深，角上＝高）。\n拖边上的金线就能改：\n· 拖东 / 西边 → 改宽\n· 拖南 / 北边 → 改深\n· 拖角上那块 → 两个一起改\n一格 = 10 厘米，自动吸附。"
	dh.add_theme_font_size_override("font_size", 11)
	dh.add_theme_color_override("font_color", Color(0.70, 0.74, 0.80))
	vb.add_child(dh)

	# 房间
	vb.add_child(_grp_title("房间"))
	var nr := HBoxContainer.new()
	vb.add_child(nr)
	nr.add_child(_lbl("名字"))
	name_in = LineEdit.new()
	# FOCUS_CLICK：只有点它才给焦点。
	# 默认的 FOCUS_ALL 会在启动时自动抢焦点 —— 抢了的话 Q/E、WASD
	# 全被输入框吃掉，镜头就一点都动不了。
	name_in.focus_mode = Control.FOCUS_CLICK
	name_in.text = room_name
	name_in.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_in.text_changed.connect(func(t: String) -> void: room_name = t)
	nr.add_child(name_in)
	var rb := Button.new()
	rb.text = "加"
	rb.pressed.connect(_do_add_room)
	nr.add_child(rb)
	room_rows = VBoxContainer.new()
	vb.add_child(room_rows)

	# 蓝图
	vb.add_child(_grp_title("蓝图"))
	# 步骤直接写在面板上 —— 不用去别处找说明
	var bhint := Label.new()
	bhint.text = "① 搭好一段（一个方块 10cm）\n② 在下面填个名字\n③ 点「框选存成蓝图」→ 在地上拖一个框\n　　框到的就是蓝图\n④ 点「摆出来」→ 盖到镜头正中"
	bhint.add_theme_font_size_override("font_size", 11)
	bhint.add_theme_color_override("font_color", Color(0.60, 0.64, 0.70))
	bhint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(bhint)
	var br := HBoxContainer.new()
	vb.add_child(br)
	bp_name_in = LineEdit.new()
	bp_name_in.focus_mode = Control.FOCUS_CLICK
	bp_name_in.placeholder_text = "蓝图名字"
	bp_name_in.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	br.add_child(bp_name_in)
	var bb := Button.new()
	bb.text = "框选存成蓝图"
	bb.tooltip_text = "在地上拖一个框，框到的就是蓝图"
	bb.pressed.connect(_begin_select)
	br.add_child(bb)
	var br2 := HBoxContainer.new()
	vb.add_child(br2)
	var ball := Button.new()
	ball.text = "整块存成蓝图"
	ball.tooltip_text = "不框，把地块上有东西的那一块整个存下来"
	ball.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ball.pressed.connect(_do_save_blueprint)
	br2.add_child(ball)
	bp_rows = VBoxContainer.new()
	vb.add_child(bp_rows)
	var brow := HBoxContainer.new()
	vb.add_child(brow)
	var bexp := Button.new()
	bexp.text = "导出蓝图库…"
	bexp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bexp.pressed.connect(func() -> void: fd_bp_save.popup_centered(Vector2i(700, 480)))
	brow.add_child(bexp)
	var bimp := Button.new()
	bimp.text = "导入蓝图库…"
	bimp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bimp.pressed.connect(func() -> void: fd_bp_open.popup_centered(Vector2i(700, 480)))
	brow.add_child(bimp)

	# 导出
	vb.add_child(_grp_title("存进游戏"))
	main_chk = CheckBox.new()
	main_chk.text = "当成自己的家（放村子中心）"
	main_chk.button_pressed = model.is_main
	main_chk.toggled.connect(func(on: bool) -> void:
		model.is_main = on
		_refresh_json())
	vb.add_child(main_chk)
	var b_save := Button.new()
	b_save.text = "存进游戏（custom_houses.json）"
	b_save.pressed.connect(_save_to_game)
	vb.add_child(b_save)
	var b_as := Button.new()
	b_as.text = "另存为 JSON…"
	b_as.pressed.connect(func() -> void: fd_save.popup_centered(Vector2i(700, 480)))
	vb.add_child(b_as)
	var b_op := Button.new()
	b_op.text = "导入 JSON…"
	b_op.pressed.connect(func() -> void: fd_open.popup_centered(Vector2i(700, 480)))
	vb.add_child(b_op)

	msg_txt = Label.new()
	msg_txt.text = ""
	msg_txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg_txt.custom_minimum_size = Vector2(0, 42)
	msg_txt.add_theme_font_size_override("font_size", 12)
	msg_txt.add_theme_color_override("font_color", Color(0.62, 0.86, 0.68))
	vb.add_child(msg_txt)

	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(sp)

	stat_txt = Label.new()
	stat_txt.add_theme_font_size_override("font_size", 12)
	vb.add_child(stat_txt)

	# ── 右下：JSON ──
	var jp := PanelContainer.new()
	jp.anchor_left = 1.0
	jp.anchor_top = 1.0
	jp.anchor_right = 1.0
	jp.anchor_bottom = 1.0
	jp.offset_left = -390.0
	jp.offset_top = -250.0
	jp.offset_right = -12.0
	jp.offset_bottom = -12.0
	root.add_child(jp)
	var jm := MarginContainer.new()
	for s2 in ["left", "right", "top", "bottom"]:
		jm.add_theme_constant_override("margin_" + s2, 8)
	jp.add_child(jm)
	var jv := VBoxContainer.new()
	jm.add_child(jv)
	var jl := Label.new()
	jl.text = "导出的 JSON"
	jl.add_theme_font_size_override("font_size", 12)
	jv.add_child(jl)
	json_text = TextEdit.new()
	json_text.editable = false
	json_text.focus_mode = Control.FOCUS_NONE
	json_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	json_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	json_text.add_theme_font_size_override("font_size", 11)
	jv.add_child(json_text)

	# ── 右上：镜头按钮 ──
	var tip := Label.new()
	tip.text = "房子编辑器 · 长夜"
	tip.anchor_left = 1.0
	tip.anchor_right = 1.0
	tip.offset_left = -380.0
	tip.offset_top = 8.0
	tip.offset_right = -14.0
	tip.offset_bottom = 30.0
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tip.add_theme_font_size_override("font_size", 13)
	tip.add_theme_color_override("font_color", Color(0.25, 0.28, 0.32))
	root.add_child(tip)

	var cam_box := VBoxContainer.new()
	cam_box.anchor_left = 1.0
	cam_box.anchor_top = 0.0
	cam_box.anchor_right = 1.0
	cam_box.anchor_bottom = 0.0
	cam_box.offset_left = -116.0
	cam_box.offset_top = 36.0
	cam_box.offset_right = -14.0
	cam_box.offset_bottom = 240.0
	cam_box.add_theme_constant_override("separation", 3)
	root.add_child(cam_box)

	var clab := Label.new()
	clab.text = "镜头"
	clab.add_theme_font_size_override("font_size", 12)
	clab.add_theme_color_override("font_color", Color(0.35, 0.38, 0.42))
	cam_box.add_child(clab)

	_cam_btn(cam_box, "⟲ 转", func() -> void: _cam_yaw += deg_to_rad(30.0); _update_cam())
	_cam_btn(cam_box, "⟳ 转", func() -> void: _cam_yaw -= deg_to_rad(30.0); _update_cam())
	_cam_btn(cam_box, "俯一点", func() -> void: _cam_pitch = clampf(_cam_pitch + 0.14, 0.30, 1.45); _update_cam())
	_cam_btn(cam_box, "平一点", func() -> void: _cam_pitch = clampf(_cam_pitch - 0.14, 0.30, 1.45); _update_cam())
	_cam_btn(cam_box, "放大 ＋", func() -> void: cam.size = clampf(cam.size * 0.85, 3.0, 44.0))
	_cam_btn(cam_box, "缩小 －", func() -> void: cam.size = clampf(cam.size * 1.18, 3.0, 44.0))
	_cam_btn(cam_box, "⌖ 回到房子", func() -> void:
		_cam_target = Vector3.ZERO
		_cam_yaw = 0.0
		_cam_pitch = 1.25
		cam.size = 15.0
		_update_cam())

	# ── 文件对话框 ──
	fd_open = FileDialog.new()
	fd_open.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd_open.access = FileDialog.ACCESS_FILESYSTEM
	fd_open.filters = PackedStringArray(["*.json ; JSON 文件"])
	fd_open.title = "导入房子 JSON"
	fd_open.file_selected.connect(_on_import)
	add_child(fd_open)

	fd_save = FileDialog.new()
	fd_save.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	fd_save.access = FileDialog.ACCESS_FILESYSTEM
	fd_save.filters = PackedStringArray(["*.json ; JSON 文件"])
	fd_save.title = "另存房子 JSON"
	fd_save.current_file = "custom_houses.json"
	fd_save.file_selected.connect(_on_save_as)
	add_child(fd_save)

	fd_bp_open = FileDialog.new()
	fd_bp_open.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd_bp_open.access = FileDialog.ACCESS_FILESYSTEM
	fd_bp_open.filters = PackedStringArray(["*.json ; JSON 文件"])
	fd_bp_open.title = "导入蓝图库"
	fd_bp_open.file_selected.connect(_on_import_blueprints)
	add_child(fd_bp_open)

	fd_bp_save = FileDialog.new()
	fd_bp_save.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	fd_bp_save.access = FileDialog.ACCESS_FILESYSTEM
	fd_bp_save.filters = PackedStringArray(["*.json ; JSON 文件"])
	fd_bp_save.title = "导出蓝图库"
	fd_bp_save.current_file = "blueprints.json"
	fd_bp_save.file_selected.connect(_on_export_blueprints)
	add_child(fd_bp_save)


func _cam_btn(parent: Node, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(100, 24)
	b.add_theme_font_size_override("font_size", 11)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _grp_title(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", Color(0.86, 0.72, 0.42))
	return l


func _lbl(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 13)
	return l


func _set_tool(t: String) -> void:
	tool = t
	anchor = Vector2i(-999, -999)
	dragging = false
	_painting = false
	_clear_preview()
	for i in tool_buttons.size():
		tool_buttons[i].button_pressed = TOOLS[i] == t


func _do_add_room() -> void:
	var x := int(model.w / 2) - 10
	var y := int(model.h / 2) - 10
	var r := model.fill_room(x, y, x + 20, y + 20)
	model.add_room(room_name, r.position.x, r.position.y, r.size.x, r.size.y)
	_rebuild()
	_refresh_json()
	_refresh_stats()
	_refresh_rooms()
	_msg("加了个房间，改名字就在下面列表里")


func _refresh_rooms() -> void:
	for c in room_rows.get_children():
		c.queue_free()
	if model.rooms.is_empty():
		var l := Label.new()
		l.text = "还没有房间"
		l.add_theme_font_size_override("font_size", 12)
		l.add_theme_color_override("font_color", Color(0.55, 0.58, 0.63))
		room_rows.add_child(l)
		return
	for i in model.rooms.size():
		var r: Dictionary = model.rooms[i]
		var row := HBoxContainer.new()
		room_rows.add_child(row)
		var e := LineEdit.new()
		e.focus_mode = Control.FOCUS_CLICK
		e.text = String(r["name"])
		e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var idx := i
		e.text_changed.connect(func(t: String) -> void:
			if idx < model.rooms.size():
				model.rooms[idx]["name"] = t
				_rebuild_labels()
				_refresh_json())
		row.add_child(e)
		var b := Button.new()
		b.text = "×"
		b.custom_minimum_size = Vector2(26, 0)
		b.pressed.connect(func() -> void:
			model.remove_room(idx)
			_rebuild()
			_refresh_json()
			_refresh_stats()
			_refresh_rooms())
		row.add_child(b)


func _refresh_stats() -> void:
	var s := model.stats()
	stat_txt.text = "地块 %.1f×%.1f 米（%d×%d 格）\n砖 %d　门 %d　窗 %d　房间 %d" % [
		model.mw(), model.mh(), model.w, model.h,
		int(s["bricks"]), int(s["doors"]), int(s["wins"]), model.rooms.size()]


func _refresh_json() -> void:
	json_text.text = model.to_json()


func _msg(t: String) -> void:
	msg_txt.text = t


# ══════════════════════════════════════════════════════════════
#  蓝图
#
#  蓝图 = 一段可以反复摆出来的方块。存的是「有内容的那一块」，
#  摆的时候按当前镜头中心落下去。
# ══════════════════════════════════════════════════════════════

func _bp_path() -> String:
	return ProjectSettings.globalize_path("res://").path_join("blueprints.json").simplify_path()


func _load_blueprints() -> void:
	blueprints.clear()
	var p := _bp_path()
	if not FileAccess.file_exists(p):
		return
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return
	var txt := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_ARRAY:
		return
	for it in parsed:
		if typeof(it) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = it
		if not d.has("grid"):
			continue
		blueprints.append(d)


func _save_blueprints() -> void:
	var p := _bp_path()
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f == null:
		_msg("蓝图库存不下来：%s" % p)
		return
	f.store_string(JSON.stringify(blueprints, "  ", false))
	f.close()


## 把当前搭的东西存成蓝图。
func _do_save_blueprint() -> void:
	var rect := model.content_rect()
	if rect.size.x <= 0 or rect.size.y <= 0:
		_msg("还没搭东西 —— 先放几块")
		return
	var nm := bp_name_in.text.strip_edges()
	if nm == "":
		nm = "蓝图%d" % (blueprints.size() + 1)
	var g: Array = []
	for y in range(rect.size.y):
		var row := ""
		for x in range(rect.size.x):
			row += model.get_cell(rect.position.x + x, rect.position.y + y)
		g.append(row)
	var rs: Array = []
	for r in model.rooms:
		var rd: Dictionary = r
		if int(rd["x"]) >= rect.position.x and int(rd["y"]) >= rect.position.y \
				and int(rd["x"]) + int(rd["w"]) <= rect.position.x + rect.size.x \
				and int(rd["y"]) + int(rd["h"]) <= rect.position.y + rect.size.y:
			rs.append({
				"name": String(rd["name"]),
				"x": int(rd["x"]) - rect.position.x, "y": int(rd["y"]) - rect.position.y,
				"w": int(rd["w"]), "h": int(rd["h"]),
			})
	blueprints.append({
		"name": nm,
		"cell": CELL,
		"w": rect.size.x, "h": rect.size.y,
		"grid": g,
		"rooms": rs,
	})
	_save_blueprints()
	_refresh_blueprints()
	_msg("蓝图「%s」存好了 —— %d×%d 格（%.1f×%.1f 米）" % [
		nm, rect.size.x, rect.size.y, rect.size.x * CELL, rect.size.y * CELL])


## 点一个蓝图 → 摆在当前镜头中心。
func _stamp_blueprint(i: int) -> void:
	if i < 0 or i >= blueprints.size():
		return
	var d: Dictionary = blueprints[i]
	var g: Array = d.get("grid", [])
	var bw := int(d.get("w", 0))
	var bh := int(d.get("h", 0))
	if g.is_empty() or bw <= 0 or bh <= 0:
		return
	# 落点：当前镜头正下方那块地，中心对齐
	var c := _cell_of(Vector3(_cam_target.x, 0.0, _cam_target.z))
	var ox := c.x - bw / 2
	var oy := c.y - bh / 2
	var r := model.stamp(g, bw, bh, ox, oy)
	_rebuild()
	_refresh_json()
	_refresh_stats()
	if r.size.x > 0:
		_msg("蓝图「%s」摆在 (%d,%d) —— %.1f×%.1f 米" % [
			String(d.get("name", "蓝图")), r.position.x, r.position.y,
			float(r.size.x) * CELL, float(r.size.y) * CELL])
	else:
		_msg("这儿摆不下这个蓝图")


func _refresh_blueprints() -> void:
	for c in bp_rows.get_children():
		c.queue_free()
	if blueprints.is_empty():
		var l := Label.new()
		l.text = "还没有蓝图。搭好一段，点「存成蓝图」"
		l.add_theme_font_size_override("font_size", 12)
		l.add_theme_color_override("font_color", Color(0.55, 0.58, 0.63))
		bp_rows.add_child(l)
		return
	for i in blueprints.size():
		var d: Dictionary = blueprints[i]
		var row := HBoxContainer.new()
		bp_rows.add_child(row)
		var l := Label.new()
		l.text = String(d.get("name", "蓝图"))
		l.add_theme_font_size_override("font_size", 12)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		var use := Button.new()
		use.text = "摆出来"
		use.tooltip_text = "盖到当前镜头正中"
		use.add_theme_font_size_override("font_size", 11)
		use.pressed.connect(_stamp_blueprint.bind(i))
		row.add_child(use)
		var cp := Button.new()
		cp.text = "复制"
		cp.tooltip_text = "复制一份，可以改名字再存"
		cp.add_theme_font_size_override("font_size", 11)
		cp.pressed.connect(_do_copy_blueprint.bind(i))
		row.add_child(cp)
		var ex := Button.new()
		ex.text = "导"
		ex.tooltip_text = "把这一个蓝图导出成 JSON"
		ex.add_theme_font_size_override("font_size", 11)
		var idx2 := i
		ex.pressed.connect(func() -> void:
			_bp_export_one = idx2
			fd_bp_save.current_file = String(blueprints[idx2].get("name", "蓝图")) + ".json"
			fd_bp_save.popup_centered(Vector2i(700, 480)))
		row.add_child(ex)
		var b := Button.new()
		b.text = "×"
		b.custom_minimum_size = Vector2(26, 0)
		var idx := i
		b.pressed.connect(func() -> void:
			blueprints.remove_at(idx)
			_save_blueprints()
			_refresh_blueprints())
		row.add_child(b)


func _on_export_blueprints(path: String) -> void:
	var data: Array = blueprints
	if _bp_export_one >= 0 and _bp_export_one < blueprints.size():
		data = [blueprints[_bp_export_one]]
	_bp_export_one = -1
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		_msg("导出失败：%s" % path)
		return
	f.store_string(JSON.stringify(data, "  ", false))
	f.close()
	if data.size() == 1:
		_msg("这一个蓝图导出好了：%s" % path)
	else:
		_msg("蓝图库导出好了：%s" % path)


func _on_import_blueprints(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		_msg("打不开：%s" % path)
		return
	var txt := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_ARRAY:
		_msg("这个 JSON 不像蓝图库")
		return
	var n := 0
	for it in parsed:
		if typeof(it) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = it
		if not d.has("grid"):
			continue
		blueprints.append(d)
		n += 1
	_save_blueprints()
	_refresh_blueprints()
	_msg("导入了 %d 个蓝图" % n)


# ══════════════════════════════════════════════════════════════
#  存 / 取
# ══════════════════════════════════════════════════════════════

## 游戏工程在哪 —— 从编辑器工程往上找 godot_demo。
## 编辑器在 <根>/工具/房子编辑器/，游戏在 <根>/godot_demo/，差两层。
## 写死相对层数不靠谱（工程挪一次就错），一层一层往上找靠谱。
func _game_json_path() -> String:
	var cur := ProjectSettings.globalize_path("res://").simplify_path()
	for i in range(6):
		var cand := cur.path_join("godot_demo")
		if FileAccess.file_exists(cand.path_join("project.godot")):
			return cand.path_join("custom_houses.json")
		cur = cur.path_join("..").simplify_path()
	return ""


func _save_to_game() -> void:
	var p := _game_json_path()
	if p == "":
		_msg("找不到游戏工程（godot_demo）—— 只能「另存为」")
		return
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f == null:
		_msg("存不进去：%s（错误 %d）" % [p, FileAccess.get_open_error()])
		return
	f.store_string(model.to_json())
	f.close()
	_msg("存好了：%s" % p)


func _on_save_as(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		_msg("另存失败：%s" % path)
		return
	f.store_string(model.to_json())
	f.close()
	_msg("另存好了：%s" % path)


func _on_import(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		_msg("打不开：%s" % path)
		return
	var txt := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		_msg("这个 JSON 不像房子文件")
		return
	if not model.from_dict(parsed):
		_msg("这个 JSON 尺寸不对，读不进来")
		return
	_rebuild()
	_refresh_json()
	_refresh_stats()
	_refresh_rooms()
	_msg("导进来了：%s（%.1f×%.1f 米）" % [model.title, model.mw(), model.mh()])


# ══════════════════════════════════════════════════════════════
#  自动拖拽自检
# ══════════════════════════════════════════════════════════════

func _screen_of(p: Vector3) -> Vector2:
	return cam.unproject_position(p)


func _auto_drag_tick() -> void:
	match _auto_stage:
		1:
			if _t > 0.3:
				_push_button(_auto_from, true)      # 按下 → 放第一块砖
				_auto_stage = 2
		2:
			if _t > 0.5:
				_push_motion(_auto_to)               # 拖过去 → 连着铺
				_auto_stage = 3
		3:
			if _t > 0.7:
				_push_button(_auto_to, false)       # 松开
				_auto_stage = 4
		4:
			if _t > 0.9:
				var ok := true
				for y in range(20, 61):
					if model.get_cell(20, y) != "#":
						printerr("[FAIL] 砖没铺出来：(%d,%d)=%s" % [20, y, model.get_cell(20, y)])
						ok = false
						break
				if model.get_cell(20, 61) == "#":
					printerr("[FAIL] 砖铺多了")
					ok = false
				if ok:
					print("[autodrag] OK  点一下放一块 → 拖动连着铺 → 41 块砖")
				print("[autodrag] focus=", ui.get_viewport().gui_get_focus_owner())
				_yaw0 = _cam_yaw
				_push_key(KEY_Q, true)          # 按住 Q
				_auto_stage = 5
		5:
			if _t > 1.05:
				_push_key(KEY_Q, false)         # 松开
				if absf(_cam_yaw - _yaw0) < 0.001:
					printerr("[FAIL] Q 键转不动镜头（可能是输入框抢了焦点）")
					_ok = false
				else:
					print("[autodrag] OK  Q 键能转镜头")
				# 在刚铺好的砖上放一道门 —— 得点砖顶
				_set_tool("door")
				var d := _screen_of(_cell_pos(20, 40) + Vector3(0, HOUSE_H, 0))
				_push_button(d, true)
				_push_button(d, false)
				_auto_stage = 6
		6:
			_auto_stage = 7
			if model.get_cell(20, 40) != "+":
				printerr("[FAIL] 门上不去：(%d,%d)=%s" % [20, 40, model.get_cell(20, 40)])
				_ok = false
			else:
				print("[autodrag] OK  门能放到砖上")
			_set_tool("room")
			_auto_from = _screen_of(_cell_pos(90, 20))
			_auto_to = _screen_of(_cell_pos(120, 50))
			_push_button(_auto_from, true)
			_auto_stage = 8
		8:
			if _t > 1.25:
				_push_motion(_auto_to)
				_auto_stage = 9
		9:
			if _t > 1.35:
				_push_button(_auto_to, false)
				_auto_stage = 10
		10:
			_auto_stage = 11
			if model.rooms.size() != 1:
				printerr("[FAIL] 拖框没盖出房间（%d 个）" % model.rooms.size())
				_ok = false
			else:
				var r: Dictionary = model.rooms[0]
				if int(r["x"]) != 90 or int(r["y"]) != 20 or int(r["w"]) != 31 or int(r["h"]) != 31:
					printerr("[FAIL] 房间尺寸不对 %d×%d" % [int(r["w"]), int(r["h"])])
					_ok = false
				else:
					print("[autodrag] OK  拖框盖出一个 3.1×3.1 米的房间")
			get_tree().quit(0 if _ok else 1)


## 蓝图端到端自检：搭东西 → 存蓝图 → 清空地块 → 盖章 → 验证落地。
##
## 这条链子上有五个环节（取内容范围 / 写 blueprints.json / 读回来 /
## 盖章到镜头中心 / 盖完的格子对不对），少一环都不算通。
func _auto_bp_tick() -> void:
	match _auto_bp_stage:
		1:
			if _t < 0.3:
				return
			# 搭一小段：一个 20 格长的横墙 + 一道门 + 几块地板
			for x in range(30, 50):
				model.set_cell(x, 30, HouseModel.EDGE)
			model.set_cell(40, 30, HouseModel.DOOR)
			for x in range(30, 34):
				model.set_cell(x, 31, HouseModel.FLOOR)
			_rebuild()
			_auto_bp_stage = 2
		2:
			if _t < 0.5:
				return
			_auto_bp_n0 = blueprints.size()
			bp_name_in.text = "测试蓝图"
			_do_save_blueprint()
			_auto_bp_stage = 3
		3:
			if _t < 0.7:
				return
			# 存进去了吗
			if blueprints.size() != _auto_bp_n0 + 1:
				printerr("[FAIL] 存完蓝图列表没多出 1 个（%d → %d）"
						% [_auto_bp_n0, blueprints.size()])
				_auto_bp_ok = false
			else:
				var d: Dictionary = blueprints[blueprints.size() - 1]
				if String(d.get("name", "")) != "测试蓝图":
					printerr("[FAIL] 蓝图名字不对：%s" % String(d.get("name", "")))
					_auto_bp_ok = false
				elif int(d.get("w", 0)) != 20 or int(d.get("h", 0)) != 2:
					printerr("[FAIL] 蓝图尺寸不对：%d×%d" % [int(d.get("w", 0)), int(d.get("h", 0))])
					_auto_bp_ok = false
				else:
					print("[autobp] OK  存成蓝图：20×2 格（2.0×0.2 米）")
			# 文件真的落盘了吗
			var p := _bp_path()
			if not FileAccess.file_exists(p):
				printerr("[FAIL] blueprints.json 没落盘：%s" % p)
				_auto_bp_ok = false
			else:
				var f := FileAccess.open(p, FileAccess.READ)
				var parsed = JSON.parse_string(f.get_as_text())
				f.close()
				if typeof(parsed) != TYPE_ARRAY \
						or (parsed as Array).size() != _auto_bp_n0 + 1:
					printerr("[FAIL] blueprints.json 内容不对")
					_auto_bp_ok = false
				else:
					print("[autobp] OK  blueprints.json 落盘，读得回来")
			_auto_bp_stage = 4
		4:
			if _t < 0.9:
				return
			# 把地块清空 —— 盖完应该还能原样出现
			for y in model.h:
				for x in model.w:
					model.set_cell(x, y, HouseModel.EMPTY)
			model.rooms.clear()
			_rebuild()
			_auto_bp_stage = 5
		5:
			if _t < 1.1:
				return
			_stamp_blueprint(blueprints.size() - 1)
			_auto_bp_stage = 6
		6:
			if _t < 1.3:
				return
			# 盖出来的东西对不对
			var c := _cell_of(Vector3(_cam_target.x, 0.0, _cam_target.z))
			var ox := c.x - 20 / 2
			var oy := c.y - 2 / 2
			var bad := 0
			for x in range(20):
				var want := "#"
				if x == 10:
					want = "+"
				if x < 4:
					want = "#"
				if model.get_cell(ox + x, oy) != want:
					bad += 1
			for x in range(4):
				if model.get_cell(ox + x, oy + 1) != ".":
					bad += 1
			if bad > 0:
				printerr("[FAIL] 盖出来的格子有 %d 个不对（落点 %d,%d）" % [bad, ox, oy])
				_auto_bp_ok = false
			else:
				print("[autobp] OK  盖出来了，格子全对（落在 %d,%d）" % [ox, oy])
			# 列表里能看见、能点
			if bp_rows.get_child_count() < 1:
				printerr("[FAIL] 蓝图列表是空的")
				_auto_bp_ok = false
			else:
				print("[autobp] OK  蓝图列表里有这一条")
			# 自检不能留垃圾 —— 把测试蓝图删掉，蓝图库还原成原样
			for i in range(blueprints.size() - 1, -1, -1):
				if String(blueprints[i].get("name", "")) == "测试蓝图":
					blueprints.remove_at(i)
			_save_blueprints()
			_refresh_blueprints()
			print("[autobp] 结果：", "全部通过" if _auto_bp_ok else "有失败项")
			get_tree().quit(0 if _auto_bp_ok else 1)


## 框选取蓝图 + 鼠标吸附方块 自检。
##
## 框选：拖一个框 → 框到的那一块直接变成蓝图（尺寸、内容都要对）。
## 吸附：鼠标移到哪一格，幽灵方块就吸到哪一格。
func _auto_sel_tick() -> void:
	match _auto_sel_stage:
		1:
			if _t < 0.3:
				return
			_auto_sel_n0 = blueprints.size()
			# 搭一段：20 格长的墙，中间第 11 格是门
			for x in range(30, 50):
				model.set_cell(x, 30, HouseModel.EDGE)
			model.set_cell(40, 30, HouseModel.DOOR)
			_rebuild()
			get_viewport().gui_release_focus()
			_auto_sel_stage = 2
		2:
			if _t < 0.5:
				return
			bp_name_in.text = "框选测试"
			_begin_select()
			if not _sel_mode:
				printerr("[FAIL] 进不了框选模式")
				_auto_sel_ok = false
			_auto_sel_stage = 3
		3:
			if _t < 0.7:
				return
			_push_button(_screen_of(_cell_pos(35, 30)), true)
			_auto_sel_stage = 4
		4:
			if _t < 0.85:
				return
			_push_motion(_screen_of(_cell_pos(45, 31)))
			_auto_sel_stage = 5
		5:
			if _t < 1.0:
				return
			_push_button(_screen_of(_cell_pos(45, 31)), false)
			_auto_sel_stage = 6
		6:
			if _t < 1.2:
				return
			if blueprints.size() != _auto_sel_n0 + 1:
				printerr("[FAIL] 框完没多出蓝图（%d → %d）" % [_auto_sel_n0, blueprints.size()])
				_auto_sel_ok = false
			else:
				var d: Dictionary = blueprints[blueprints.size() - 1]
				var bw := int(d.get("w", 0))
				var bh := int(d.get("h", 0))
				if bw != 11 or bh != 2:
					printerr("[FAIL] 框的尺寸不对：%d×%d（要 11×2）" % [bw, bh])
					_auto_sel_ok = false
				else:
					var rows: Array = d.get("grid", [])
					var row0 := String(rows[0]) if rows.size() > 0 else ""
					if row0.length() != 11 or row0.substr(5, 1) != "+":
						printerr("[FAIL] 框出来的内容不对：%s" % row0)
						_auto_sel_ok = false
					else:
						print("[autosel] OK  框选 11×2 格 → 直接变成蓝图（门在第 6 格）")
			if _sel_mode:
				printerr("[FAIL] 框完还在框选模式")
				_auto_sel_ok = false
			_auto_sel_stage = 7
		7:
			if _t < 1.4:
				return
			# 鼠标吸附：把鼠标挪到 (60,40)，幽灵方块该吸到那一格
			_push_motion(_screen_of(_cell_pos(60, 40)))
			_auto_sel_stage = 8
		8:
			if _t < 1.7:
				return
			if not _hover_on:
				printerr("[FAIL] 鼠标方块没出现")
				_auto_sel_ok = false
			elif _hover_cell.x != 60 or _hover_cell.y != 40:
				printerr("[FAIL] 鼠标方块吸错格了：(%d,%d)" % [_hover_cell.x, _hover_cell.y])
				_auto_sel_ok = false
			elif not mm_hover.visible or not mm_hover_plate.visible:
				printerr("[FAIL] 鼠标方块没画出来")
				_auto_sel_ok = false
			else:
				print("[autosel] OK  鼠标方块吸到 (60,40)，落点那一小片也在")
			# 清理，别把测试蓝图留给张老师
			for i in range(blueprints.size() - 1, -1, -1):
				if String(blueprints[i].get("name", "")) == "框选测试":
					blueprints.remove_at(i)
			_save_blueprints()
			_refresh_blueprints()
			print("[autosel] 结果：", "全部通过" if _auto_sel_ok else "有失败项")
			get_tree().quit(0 if _auto_sel_ok else 1)


## 自检：拖地块的边改尺寸。开窗口跑：
##   Godot --path . -- --autodim
##
## 查四件事：
##   ① 东边那条线上按下去，抓到的是「改宽」
##   ② 地块正中不许抓到手柄（那里得能放砖）
##   ③ 往外拖 1 米 → 宽 +2 米（地块以原点为中心，所以是两倍）
##   ④ 角上抓的是「两个一起改」，两个都动
func _auto_dim_tick() -> void:
	match _adim_stage:
		1:
			if _t < 0.35:
				return
			# 先拉远一点：地块默认 13×11 米，cam.size=15 时四角正好被
			# 右下角的 JSON 面板和左侧面板压住 —— 那是**测试点位**的问题，
			# 不是功能的问题。拉远到 26 米，四角就都落在空白处了。
			cam.size = 26.0
			_adim_w0 = model.w
			var mx := model.mw() * 0.5
			var mp := _screen_of(Vector3(mx + 0.25, 0.0, 0.0))
			var h := _handle_at(mp)
			if h != "w":
				printerr("[FAIL] 东边没抓到手柄，抓到的是「%s」" % h)
				_adim_ok = false
			if _handle_at(_screen_of(Vector3.ZERO)) != "":
				printerr("[FAIL] 地块正中居然抓到了手柄 —— 会跟放砖抢点击")
				_adim_ok = false
			if lbl_dim_w.text != "宽 %.1f 米" % model.mw():
				printerr("[FAIL] 宽度数字没贴到边上：%s" % lbl_dim_w.text)
				_adim_ok = false
			_push_button(mp, true)
			_adim_stage = 2
		2:
			if _t < 0.55:
				return
			_push_motion(_screen_of(Vector3(model.mw() * 0.5 + 1.0, 0.0, 0.0)))
			_adim_stage = 3
		3:
			if _t < 0.75:
				return
			_push_button(Vector2.ZERO, false)
			_adim_stage = 4
		4:
			if _t < 0.95:
				return
			var dw := model.w - _adim_w0
			if absi(dw - 20) > 2:
				printerr("[FAIL] 往外拖 1 米，宽度该 +20 格，实际 %+d 格（%d→%d）" % [
					dw, _adim_w0, model.w])
				_adim_ok = false
			else:
				print("[autodim] OK  拖东边 1 米 → 宽 +2.0 米（%d→%d 格）" % [_adim_w0, model.w])
			_adim_w0 = model.w
			_adim_h0 = model.h
			var cp := _screen_of(Vector3(model.mw() * 0.5 + 0.22, 0.0,
					-(model.mh() * 0.5 + 0.22)))
			var h2 := _handle_at(cp)
			if h2 != "wd":
				printerr("[FAIL] 角上没抓到手柄，抓到的是「%s」" % h2)
				_adim_ok = false
			_push_button(cp, true)
			_adim_stage = 5
		5:
			if _t < 1.15:
				return
			_push_motion(_screen_of(Vector3(model.mw() * 0.5 + 1.0, 0.0,
					-(model.mh() * 0.5 + 1.0))))
			_adim_stage = 6
		6:
			if _t < 1.35:
				return
			_push_button(Vector2.ZERO, false)
			_adim_stage = 7
		7:
			if _t < 1.55:
				return
			var gw := model.w - _adim_w0
			var gh := model.h - _adim_h0
			if absi(gw - 20) > 2 or absi(gh - 20) > 2:
				printerr("[FAIL] 拖角上该两个一起 +20 格，实际 宽%+d 深%+d" % [gw, gh])
				_adim_ok = false
			else:
				print("[autodim] OK  拖角上 → 宽深各 +2.0 米（%dx%d 格）" % [model.w, model.h])
			if lbl_dim_d.text != "深 %.1f 米" % model.mh():
				printerr("[FAIL] 深度数字没跟着改：%s" % lbl_dim_d.text)
				_adim_ok = false
			print("[autodim] %s  地块 %.1f×%.1f 米，数字：%s / %s / %s" % [
				"PASS" if _adim_ok else "FAIL",
				model.mw(), model.mh(),
				lbl_dim_w.text, lbl_dim_d.text, lbl_dim_h.text])
			_adim_stage = 0
			get_tree().quit(0 if _adim_ok else 1)


func _push_button(pos: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	get_viewport().push_input(ev)


func _push_motion(pos: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.global_position = pos
	get_viewport().push_input(ev)


func _push_key(keycode: int, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.pressed = pressed
	get_viewport().push_input(ev)
