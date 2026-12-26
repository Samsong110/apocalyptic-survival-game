# ══════════════════════════════════════════════════════════════════
#  main.gd — 《长夜 · 末日求生》主场景
#
#  和 261007_青石镇\godot_demo 同一套做法：
#    · Godot 4.7 + GL Compatibility，零美术资源
#    · 人物 / 场景 / 丧尸 全部程序化建模
#    · 数值全在 data/tune.json
#    · 调试自检钩子用命令行参数（--shot=秒 --wave=N --seed=N --demo）
#
#  和它的分工：
#    sim.gd  = 纯模拟（能 headless 跑）
#    本文件  = 只负责把 sim 的状态画出来 + 收键盘鼠标
# ══════════════════════════════════════════════════════════════════
extends Node3D

const MAX_STEP := 0.05

var tune: Dictionary = {}
var cam_cfg: Dictionary = {}
var light_cfg: Dictionary = {}
var fx_cfg: Dictionary = {}
var sky_cfg: Dictionary = {}
var build_cfg: Dictionary = {}
var zdef: Dictionary = {}
var wdef: Dictionary = {}
var bdef: Dictionary = {}
var sim: Sim = null

var rng := RandomNumberGenerator.new()
var font: Font

# ── 场景根（重开时要整棵拔掉重建）──────────────────────
var world: Node3D
var hero: Node3D
var hero_pivot: Node3D
var hero_body: MeshInstance3D
var hero_head: MeshInstance3D
var hero_gun: MeshInstance3D
var wep_pivot: Node3D
var wep_nodes: Dictionary = {}          # 武器 id -> 手上那把的模型节点
var hero_legL: MeshInstance3D
var hero_legR: MeshInstance3D
var hero_armL: MeshInstance3D
var hero_armR: MeshInstance3D
var torch: SpotLight3D
var muzzle_light: OmniLight3D
var hero_ring_mat: StandardMaterial3D

# ── 环境（昼夜）────────────────────────────────────────
var env: Environment
var sun: DirectionalLight3D
var sky_cur: Dictionary = {}        # 当前插值出来的天空参数
var sky_prev: String = "day"
var sky_next: String = "day"
var sky_mix := 1.0

# ── 建造 / 资源视图 ────────────────────────────────────
var bldview: Array[Node3D] = []          # 已建造的东西
var siteview: Array[Node3D] = []         # 正在施工的工地
var resview: Array[Node3D] = []          # 料堆
var build_mode := false
var build_pick := 0                      # 面板里选中的建造项
var hover_cell := Vector2i(-1, -1)       # 鼠标指着的那一格
var radius_ring: Node3D      # 自己家院子的地界（不再是建造范围）
var hover_marker: Node3D


# ── 对象池 ───────────────────────────────────────────────
var zview: Dictionary = {}          # uid -> Node3D
var zfree: Array[Node3D] = []
var pickview: Dictionary = {}       # index -> Node3D
var pickfree: Array[Node3D] = []
var partview: Array[MeshInstance3D] = []
var partfree: Array[MeshInstance3D] = []
var decalview: Array[MeshInstance3D] = []
var decalfree: Array[MeshInstance3D] = []
var traceview: Array[MeshInstance3D] = []
var tracefree: Array[MeshInstance3D] = []

var m_unit: SphereMesh

# ── 相机 ───────────────────────────────────────────────
var cam: Camera3D
var cam_pivot := Vector3.ZERO
var cam_yaw := 0.0
var cam_pitch := 1.04
var cam_zoom := 1.0
var cam_shake := Vector3.ZERO

# ── HUD ────────────────────────────────────────────────
var hud: CanvasLayer
var hp_bar: ColorRect
var st_bar: ColorRect
var hp_txt: Label
var ammo_txt: Label
var wep_txt: Label
var wave_txt: Label
var sub_txt: Label
var site_txt: Label
var site_slots: Array[ColorRect] = []   # 施工进度条（8 格，HUD 上的 2D 方块）
var kill_txt: Label
var res_txt: Label
var feed: RichTextLabel
var cross: Control
var over_panel: Control
var over_txt: Label
var hint: Label
var build_panel: Control
var build_stock_lbl: Label
var build_foot_lbl: Label
var build_tab_btns: Array[Button] = []
var build_boxes: Array[Control] = []
var build_cards: Array[Dictionary] = []
var build_tab := 0                  # 0 = 室外，1 = 室内，2 = 采集
# 树和废料堆的 MultiMesh —— 会被采掉，得能重建
var tree_mesh: Mesh
var tree_mm: MultiMeshInstance3D
var scrap_mesh: Mesh
var scrap_mm: MultiMeshInstance3D

# 建造分类的顺序和配色。全局一份，UI 和数值都对得上。
const CAT_ORDER := ["生存", "防御", "攻击"]
const CAT_COLOR := {
	"生存": Color(0.36, 0.68, 0.50),
	"防御": Color(0.40, 0.57, 0.80),
	"攻击": Color(0.82, 0.45, 0.33),
}
# 三个页签：室外 / 室内 / 采集。第三个不是工事，是干活。
const TAB_NAMES := ["室外", "室内", "采集"]
const TAB_COUNT := 3
const GATHER_COLOR := Color(0.82, 0.70, 0.42)
# 三种资源的简称，UI 上用
const RES_NAME := {"wood": "木", "scrap": "铁", "parts": "零件"}
const CardIcon = preload("res://tools/card_icon.gd")

# ── 音频（程序合成，零资源）────────────────────────────
var snd: Dictionary = {}
var players: Array[AudioStreamPlayer] = []
var p_idx := 0
var muted := false

# ── 状态 ───────────────────────────────────────────────
var running := true
var paused := false
var death_t := -1.0
var reload_latch := false
var best_night := 0
var best_kills := 0
var _acc := 0.0
var _hit_flash := 0.0
var _hit_mark := 0.0
var _shot_out := "user://shot.png"
var _auto_last := Vector2.ZERO
var _auto_stuck := 0.0

# 调试参数
var _seed := 0
var _dev_wave := 0
var _demo := false
var _dev_build := false
var _dev_autoplace := false
var _dev_mouse := Vector2(-1, -1)
var _dev_stock := 0
var _dev_away := 0                        # 调试：把玩家钉在离工地 N 格远的地方
var _dev_tab := -1                        # 调试：建造栏初始页签（0 室外 / 1 室内 / 2 采集）
var _dev_indoor := false                  # 调试：托管机器人优先建室内工事
var _dev_zoom := 0.0                      # 调试：相机缩放（0 = 不干预）
var _dev_cam := Vector2(-999.0, -999.0)  # 调试：镜头钉在某个格（不跟随玩家）
var _dev_tp := Vector2(-999.0, -999.0)   # 调试：把玩家传送到某个格
var _dev_chop := false                   # 调试：开局砍掉离玩家最近的一棵树
var _shot_at := -1.0
var _dump_at := -1.0


# ══════════════════════════════════════════════════════════
#  启动
# ══════════════════════════════════════════════════════════

func _ready() -> void:
	rng.randomize()
	_parse_dev_args()

	_load_tune()
	_load_font()
	_load_record()
	_make_audio()

	sim = Sim.new()
	_start_run()


func _load_tune() -> void:
	var raw := FileAccess.get_file_as_string("res://data/tune.json")
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("tune.json 读取失败")
		return
	tune = parsed
	cam_cfg = tune["camera"]
	light_cfg = tune["light"]
	fx_cfg = tune["fx"]
	sky_cfg = tune["sky"]
	build_cfg = tune["build"]
	for d in tune["zombies"]:
		var dd: Dictionary = d
		zdef[str(dd["id"])] = dd
	for w in tune["weapons"]:
		var wd: Dictionary = w
		wdef[str(wd["id"])] = wd
	for b in tune["build"]["items"]:
		var bd: Dictionary = b
		bdef[str(bd["id"])] = bd


func _load_font() -> void:
	for p in [
		"C:/Windows/Fonts/simhei.ttf",
		"C:/Windows/Fonts/Deng.ttf",
		"C:/Windows/Fonts/msyh.ttc",
		"C:/Windows/Fonts/simsun.ttc",
	]:
		if not FileAccess.file_exists(p):
			continue
		var f := FontFile.new()
		if f.load_dynamic_font(p) == OK:
			font = f
			return
	font = ThemeDB.fallback_font


func _parse_dev_args() -> void:
	for a in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		var s := str(a)
		if s.begins_with("--seed="):
			_seed = int(s.substr(7))
		elif s.begins_with("--wave=") or s.begins_with("--night="):
			# 夜里是打怪的主战场，--night 是正名，--wave 留着当别名
			_dev_wave = int(s.substr(s.find("=") + 1))
		elif s.begins_with("--shot="):
			_shot_at = float(s.substr(7))
		elif s.begins_with("--shot-to="):
			_shot_out = str(s.substr(10))
		elif s.begins_with("--dump="):
			_dump_at = float(s.substr(7))
		elif s == "--demo":
			_demo = true
		elif s == "--build":
			_dev_build = true
		elif s == "--autoplace":
			_dev_autoplace = true
		elif s.begins_with("--mouse="):
			var parts := s.substr(7).split(",")
			if parts.size() >= 2:
				_dev_mouse = Vector2(float(parts[0]), float(parts[1]))
		elif s.begins_with("--stock="):
			_dev_stock = int(s.substr(8))
		elif s.begins_with("--away="):
			_dev_away = int(s.substr(7))
		elif s.begins_with("--tab="):
			_dev_tab = int(s.substr(6))
		elif s == "--indoor":
			_dev_indoor = true
		elif s.begins_with("--zoom="):
			_dev_zoom = float(s.substr(7))
		elif s.begins_with("--cam="):
			var cp := s.substr(6).split(",")
			if cp.size() >= 2:
				_dev_cam = Vector2(float(cp[0]), float(cp[1]))
		elif s.begins_with("--tp="):
			var tp := s.substr(5).split(",")
			if tp.size() >= 2:
				_dev_tp = Vector2(float(tp[0]), float(tp[1]))
		elif s == "--chop":
			_dev_chop = true


func _start_run() -> void:
	if world != null:
		world.queue_free()
		zview.clear()
		pickview.clear()
		for n in zfree:
			n.queue_free()
		for n in pickfree:
			n.queue_free()
		for n in partfree:
			n.queue_free()
		for n in decalfree:
			n.queue_free()
		for n in tracefree:
			n.queue_free()
		zfree.clear()
		pickfree.clear()
		partfree.clear()
		decalfree.clear()
		tracefree.clear()

	world = Node3D.new()
	add_child(world)

	sim.setup(tune, _seed)
	if _dev_wave > 0:
		sim.jump_to_wave(_dev_wave)
	if _dev_stock > 0:
		# 调试用：凭空给一堆料，好让营地一圈墙立刻起来
		sim.res_stocks["wood"] = int(sim.res_stocks["wood"]) + _dev_stock
		sim.res_stocks["scrap"] = int(sim.res_stocks["scrap"]) + _dev_stock

	_make_environment()
	_make_ground()
	_make_walls()
	_make_custom_fine()
	_make_props()
	_make_build_zone()
	_make_pools()
	_make_player()
	_make_camera()
	_make_hud()

	build_mode = _dev_build
	build_pick = 0
	if _dev_tab >= 0:
		build_tab = clampi(_dev_tab, 0, TAB_COUNT - 1)
	hover_cell = Vector2i(-1, -1)
	death_t = -1.0
	_hit_flash = 0.0
	# 调试：把玩家挪到最近的一棵树旁边，开一个伐木的活儿
	if _dev_chop:
		_dev_chop = false
		var tc := sim.nearest_of(sim.OK_TREE)
		if tc.x >= 0:
			sim.player["x"] = float(tc.x) + 0.5
			sim.player["y"] = float(tc.y) + 0.5
			sim.scavenge_at(tc.x, tc.y, "chop")
			_push_log("[color=#8fd0b8]调试：砍最近的树 %d,%d[/color]" % [tc.x, tc.y])
	if over_panel:
		over_panel.visible = false


# ══════════════════════════════════════════════════════════
#  场景
# ══════════════════════════════════════════════════════════

func _make_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(sky_cfg["day"]["bg"])
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(sky_cfg["day"]["ambient_col"])
	env.ambient_light_energy = float(sky_cfg["day"]["ambient"])

	env.fog_enabled = true
	env.fog_light_color = Color(sky_cfg["day"]["fog_col"])
	env.fog_density = float(sky_cfg["day"]["fog"])

	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(float(sky_cfg["day"]["sun_pitch"]), float(sky_cfg["day"]["sun_yaw"]), 0.0)
	sun.light_color = Color(sky_cfg["day"]["sun_col"])
	sun.light_energy = float(sky_cfg["day"]["sun"])
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 48.0
	world.add_child(sun)

	_apply_sky()


## 昼夜的光照在每个时段的最后 4 秒里渐变到下一个时段。
## 黄昏和黎明本身就是过渡段，所以是「上一段的尾巴 + 过渡段」两次渐变。
func _next_phase(p: String) -> String:
	match p:
		"day":
			return "dusk"
		"dusk":
			return "night"
		"night":
			return "dawn"
		"dawn":
			return "day"
	return "day"


func _apply_sky() -> void:
	if env == null or sun == null:
		return
	var a: Dictionary = sky_cfg.get(sim.day_phase, sky_cfg["day"])
	var b: Dictionary = sky_cfg.get(_next_phase(sim.day_phase), sky_cfg["day"])
	var tr := 4.0
	var k := 0.0
	if sim.phase_len > tr:
		k = clampf((sim.phase_t - (sim.phase_len - tr)) / tr, 0.0, 1.0)

	env.ambient_light_energy = lerpf(float(a["ambient"]), float(b["ambient"]), k)
	env.ambient_light_color = Color(a["ambient_col"]).lerp(Color(b["ambient_col"]), k)
	env.fog_density = lerpf(float(a["fog"]), float(b["fog"]), k)
	env.fog_light_color = Color(a["fog_col"]).lerp(Color(b["fog_col"]), k)
	env.background_color = Color(a["bg"]).lerp(Color(b["bg"]), k)

	sun.light_energy = lerpf(float(a["sun"]), float(b["sun"]), k)
	sun.light_color = Color(a["sun_col"]).lerp(Color(b["sun_col"]), k)
	sun.rotation_degrees = Vector3(
		lerpf(float(a["sun_pitch"]), float(b["sun_pitch"]), k),
		lerpf(float(a["sun_yaw"]), float(b["sun_yaw"]), k),
		0.0)
	# 阴影浓度。全黑的阴影在俯视角里会挡住地上的料堆 ——
	# 白天调到半透明，晚上再压实。
	sun.shadow_opacity = lerpf(float(a.get("shadow", 1.0)), float(b.get("shadow", 1.0)), k)

	# 手电是天黑之后才顶事的那个光。白天开着反而像在演。
	if torch:
		var want := float(light_cfg["torch_energy"])
		if sim.day_phase == "day":
			want *= 0.35
		elif sim.day_phase == "dusk":
			want *= 0.75
		torch.light_energy = want

	# 脚下那圈光环：夜里要亮，白天要收。
	# 白天还开满的话会曝成白饼，反而看不见人。
	if hero_ring_mat:
		var ring_e := 2.2
		if sim.day_phase == "day":
			ring_e = 0.35
		elif sim.day_phase == "dusk":
			ring_e = 1.2
		elif sim.day_phase == "dawn":
			ring_e = 1.0
		hero_ring_mat.emission_energy_multiplier = ring_e


# ══════════════════════════════════════════════════════════
#  地面 / 障碍 / 乡村道具
#
#  地面是分层的：底下整片草地，路、院子、田块是画在上面的贴片。
#  障碍按类型分四拨画：土房、篱笆、树、柴垛。
#  所有贴图都是现画的，64×64，一个像素一个像素填。
# ══════════════════════════════════════════════════════════

## 底：整片草地
func _make_ground() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _ground_tex("grass", 0.0)
	mat.uv1_scale = Vector3(float(sim.map_w), float(sim.map_h), 1.0)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	mat.roughness = 1.0

	var plane := PlaneMesh.new()
	plane.size = Vector2(float(sim.map_w), float(sim.map_h))
	plane.material = mat

	var gi := MeshInstance3D.new()
	gi.mesh = plane
	gi.position = Vector3(float(sim.map_w) * 0.5, 0.0, float(sim.map_h) * 0.5)
	world.add_child(gi)

	# 路 / 院子 / 田块 / 屋里地板，铺在草地上
	_make_ground_patch(sim.TK_PATH, "path", 0.020, 0.0)
	_make_ground_patch(sim.TK_YARD, "yard", 0.032, 0.0)
	_make_ground_patch(sim.TK_FIELD, "field", 0.044, 1.0)
	_make_ground_patch(sim.TK_FLOOR, "floor", 0.026, 0.0)


## 一层地贴：同 kind 的格子合成一个 MultiMesh
func _make_ground_patch(kind: int, tex: String, y: float, stripes: float) -> void:
	var n := 0
	for gy in sim.map_h:
		for gx in sim.map_w:
			if sim.tile_kind[gy * sim.map_w + gx] == kind:
				n += 1
	if n == 0:
		return

	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	quad.orientation = PlaneMesh.FACE_Y

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = quad
	mm.instance_count = n

	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _ground_tex(tex, stripes)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	mat.roughness = 1.0

	var i := 0
	for gy in sim.map_h:
		for gx in sim.map_w:
			if sim.tile_kind[gy * sim.map_w + gx] != kind:
				continue
			mm.set_instance_transform(i, Transform3D(Basis(), Vector3(gx + 0.5, y, gy + 0.5)))
			i += 1

	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(mi)


## 现画一张 64×64 的地面贴图
func _ground_tex(kind: String, stripes: float) -> ImageTexture:
	var pal: Dictionary = tune["ground"]
	var img := Image.create_empty(64, 64, false, Image.FORMAT_RGB8)
	var base := Color(pal[kind]) if pal.has(kind) else Color(0.3, 0.3, 0.3)
	var alt := Color(pal[kind + "2"]) if pal.has(kind + "2") else base
	for y in 64:
		for x in 64:
			var n := rng.randf_range(-0.018, 0.018)
			var c := base
			if kind == "grass":
				# 草皮一块深一块浅
				c = base.lerp(alt, rng.randf() * 0.75)
			elif kind == "path" and rng.randf() < 0.05:
				c = base.lightened(0.10)     # 几颗石子
			elif kind == "field":
				# 一垄一垄。周期取 8，64 能整除 —— 这样相邻格子的垄是对得上的
				c = base if (y % 8) < 3 else Color(pal["furrow"])
			elif kind == "floor":
				# 屋里铺的旧木板。横向的板缝，板与板之间颜色略有差别
				var plank := int(y / 8)
				c = base if (plank % 2) == 0 else base.lerp(alt, 0.55)
				if y % 8 == 0:
					c = c.darkened(0.35)
			c = Color(c.r + n, c.g + n, c.b + n)
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


## 自定义房子的细墙 —— 10cm 一块，单独画。
##
## 粗格子那套（1 米的大盒子）不画它们，
## 不然 10cm 的细墙会被一个 1 米的大盒子盖住，变成一堵一堵的厚墙。
## 房顶也不套那套大屋檐 + 房脊梁 —— 房脊横在屋子正中会挡视线。
## 改在细墙顶上压一条细檐：还是房子，但不挡屋里。
func _make_custom_fine() -> void:
	if sim.custom_fine.is_empty():
		return
	var pal: Dictionary = tune["obs"]
	var hh := float(tune["map"].get("house_h", 1.8))
	var wood := Color(0.36, 0.26, 0.16)
	# 按「一格多长」分组 —— 不同房子可能一个 10cm、一个 1m（老存档）
	var groups := {}
	for hi in range(sim.custom_fine.size()):
		var hd: Dictionary = sim.custom_fine[hi]
		var c := float(hd["cell"])
		if not groups.has(c):
			groups[c] = {"walls": [], "sills": [], "glasses": [], "eaves": [],
					"roof": pal["roof"]}
		var g: Dictionary = groups[c]
		# 主屋的檐颜色不一样，一眼认得出哪个是自己家
		if hi < sim.custom_houses.size() \
				and bool(sim.custom_houses[hi].get("main", false)):
			g["roof"] = pal.get("roof_home", pal["roof"])
		var fw := int(hd["fw"])
		var fh := int(hd["fh"])
		var chars: PackedByteArray = hd["chars"]
		for fy in fh:
			for fx in fw:
				var cc := int(chars[fy * fw + fx])
				if cc != sim.CH_EDGE and cc != sim.CH_INNER and cc != sim.CH_WIN \
						and cc != sim.CH_DOOR:
					continue
				var p := Vector3(float(hd["x"]) + (float(fx) + 0.5) * c, 0.0,
						float(hd["y"]) + (float(fy) + 0.5) * c)
				if cc == sim.CH_DOOR:
					# 门本身不画墙 —— 门框在下面按「1 米门洞」统一画
					continue
				if cc == sim.CH_WIN:
					g["sills"].append(Transform3D(Basis(), p + Vector3(0, 0.31, 0)))
					g["glasses"].append(Transform3D(Basis(), p + Vector3(0, 1.21, 0)))
				else:
					# 砖画成**上下叠起来的小方块** —— 不叠的话就是一根光板墙，
					# 看着像墙不像砖。每层 10cm，层与层之间留 4mm 缝。
					var courses := 18
					var gap := 0.004
					var ch := (hh - float(courses - 1) * gap) / float(courses)
					var step := ch + gap
					for k in courses:
						g["walls"].append(Transform3D(Basis(),
								p + Vector3(0, float(k) * step + ch * 0.5, 0)))
					# 屋檐正好一格宽 —— 再宽每格就重叠 50%，共面会 z-fighting
					# （墙顶上会出现一道道斑马纹）。贴着墙顶放，不留缝。
					g["eaves"].append(Transform3D(Basis(), p + Vector3(0, hh + 0.09, 0)))
	for ck in groups.keys():
		var c2 := float(ck)
		var g2: Dictionary = groups[ck]
		# 每种块用自己的网格 —— BoxMesh 是共享资源，尺寸不一样就得各建各的
		var gap2 := 0.004
		var courses2 := 18
		var ch2 := (hh - float(courses2 - 1) * gap2) / float(courses2)
		var wb := BoxMesh.new()
		wb.size = Vector3(c2 - gap2, ch2, c2 - gap2)
		_fine_mm(wb, Color(pal["building"]), g2["walls"])
		var sb := BoxMesh.new()
		sb.size = Vector3(c2, 0.62, c2)
		_fine_mm(sb, Color(pal["building"]), g2["sills"])
		var gb := BoxMesh.new()
		gb.size = Vector3(c2, 1.18, c2)
		_fine_mm(gb, Color(pal.get("window", "#7d94a3")), g2["glasses"])
		var eb := BoxMesh.new()
		eb.size = Vector3(c2 * 1.0, 0.18, c2 * 1.0)
		_fine_mm(eb, Color(g2["roof"]), g2["eaves"])
	_make_fine_doors(hh, wood)


## 自定义房子的门框。
##
## 编辑器里门是一个 10cm 的格子，但玩家 0.6 米宽，钻不过 10cm 的缝 ——
## 所以门那一粗格整个打通，实际门洞是 1 米宽。
## 门框就照着这个 1 米门洞画：一根 1 米长的过梁 + 两根立柱。
## 不然框是 10cm、洞是 1 米，怎么看怎么别扭。
func _make_fine_doors(hh: float, wood: Color) -> void:
	var mat := _mat(wood, 0.95)
	var post := BoxMesh.new()
	post.size = Vector3(0.16, hh, 0.16)
	var lintel_y := BoxMesh.new()
	lintel_y.size = Vector3(0.16, 0.16, 1.0)     # 墙沿 Y 延展 → 过梁沿 Z
	var lintel_x := BoxMesh.new()
	lintel_x.size = Vector3(1.0, 0.16, 0.16)     # 墙沿 X 延展 → 过梁沿 X
	for dfr in sim.door_frames:
		var d: Dictionary = dfr
		if not bool(d.get("fine", false)):
			continue
		var c := float(d["cell"])
		var per := int(d["per"])
		var ox := float(d["ox"])
		var oy := float(d["oy"])
		var cx := int(d["cx"])
		var cy := int(d["cy"])
		var fx := int(d["fx"])
		var fy := int(d["fy"])
		if bool(d["axis_y"]):
			# 墙是一竖条 → 门洞竖着开 1 米
			var wx := ox + (float(fx) + 0.5) * c
			var y0 := oy + float(cy * per) * c
			var y1 := oy + float((cy + 1) * per) * c
			_add(world, post, Vector3(wx, hh * 0.5, y0), mat)
			_add(world, post, Vector3(wx, hh * 0.5, y1), mat)
			_add(world, lintel_y, Vector3(wx, hh, (y0 + y1) * 0.5), mat)
		else:
			# 墙是一横条 → 门洞横着开 1 米
			var wy := oy + (float(fy) + 0.5) * c
			var x0 := ox + float(cx * per) * c
			var x1 := ox + float((cx + 1) * per) * c
			_add(world, post, Vector3(x0, hh * 0.5, wy), mat)
			_add(world, post, Vector3(x1, hh * 0.5, wy), mat)
			_add(world, lintel_x, Vector3((x0 + x1) * 0.5, hh, wy), mat)


func _fine_mm(mesh: Mesh, col: Color, items: Array) -> void:
	if items.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = items.size()
	for i in items.size():
		mm.set_instance_transform(i, items[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.95
	mi.material_override = mat
	world.add_child(mi)


## 障碍：按种类分四拨画，每拨一个 MultiMesh
func _make_walls() -> void:
	var pal: Dictionary = tune["obs"]

	# 1. 土房
	# 房子的墙比别的障碍矮 —— 因为屋里现在是能进、能建的，
	# 墙一高，俯视就什么都看不见了（2.6 米的墙在 60° 俯视下挡住身后一格半）。
	var hh := float(tune["map"].get("house_h", 1.8))
	var box := BoxMesh.new()
	box.size = Vector3(1.0, hh, 1.0)
	_make_obs_multimesh(box, sim.OK_BUILDING, Color(pal["building"]), hh * 0.5, 0.0)

	# 2. 篱笆（两根柱 + 两道横杆，合成一个网格）
	var fence := SurfaceTool.new()
	fence.begin(Mesh.PRIMITIVE_TRIANGLES)
	for spec in [[-0.40, 0.0, 0.09, 1.05, 0.09],
			[0.40, 0.0, 0.09, 1.05, 0.09],
			[0.0, 0.32, 0.85, 0.06, 0.05],
			[0.0, 0.72, 0.85, 0.06, 0.05]]:
		var b := BoxMesh.new()
		b.size = Vector3(spec[2], spec[3], spec[4])
		fence.append_from(b, 0, Transform3D(Basis(), Vector3(spec[0], spec[1], 0.0)))
	_make_obs_multimesh(fence.commit(), sim.OK_FENCE, Color(pal["fence"]), 0.0, 0.0)

	# 3. 树（树干 + 树冠，合成一个网格）
	var tree := SurfaceTool.new()
	tree.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.07
	trunk.bottom_radius = 0.09
	trunk.height = 0.8
	trunk.radial_segments = 6
	tree.append_from(trunk, 0, Transform3D(Basis(), Vector3(0, 0.4, 0)))
	var canopy := CylinderMesh.new()
	canopy.top_radius = 0.06
	canopy.bottom_radius = 0.48
	canopy.height = 1.5
	canopy.radial_segments = 8
	tree.append_from(canopy, 0, Transform3D(Basis(), Vector3(0, 1.35, 0)))
	tree_mesh = tree.commit()
	tree_mm = _make_obs_multimesh(tree_mesh, sim.OK_TREE, Color(pal["tree"]), 0.0, 0.0, 0.10)

	# 4. 柴垛 / 草垛
	var hay := CylinderMesh.new()
	hay.top_radius = 0.10
	hay.bottom_radius = 0.50
	hay.height = 1.15
	hay.radial_segments = 8
	_make_obs_multimesh(hay, sim.OK_HAY, Color(pal["hay"]), 0.0, 0.0)

	# 5. 废料堆：一堆锈铁。拆开能出废铁，拆完那格就空了。
	var junk := SurfaceTool.new()
	junk.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in range(5):
		var jb := BoxMesh.new()
		jb.size = Vector3(0.34, 0.18, 0.28)
		junk.append_from(jb, 0, Transform3D(Basis(), Vector3(
			rng.randf_range(-0.20, 0.20), 0.09 + float(k / 3) * 0.17,
			rng.randf_range(-0.20, 0.20))))
	scrap_mesh = junk.commit()
	scrap_mm = _make_obs_multimesh(scrap_mesh, sim.OK_SCRAP, Color(pal["scrap"]), 0.0, 0.0)

	# 6. 窗：一段矮墙 + 一块玻璃。挡路，但比实墙矮 —— 站在窗边能看见外面。
	var win := SurfaceTool.new()
	win.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sill := BoxMesh.new()
	sill.size = Vector3(1.0, 0.62, 1.0)
	win.append_from(sill, 0, Transform3D(Basis(), Vector3(0, 0.31, 0)))
	var glass := BoxMesh.new()
	glass.size = Vector3(1.0, 1.18, 1.0)
	win.append_from(glass, 0, Transform3D(Basis(), Vector3(0, 0.62 + 0.59, 0)))
	_make_obs_multimesh(win.commit(), sim.OK_WINDOW, Color(pal.get("window", "#7d94a3")), 0.0, 0.0)

	# 房子的屋顶。
	#
	# 这一版的命根子是室内建造 —— 屋里要能看清、能摆东西。
	# 整片斜板 = 俯视全糊住，室内建造等于没做；
	# 满屋细椽子 = 不挡了，可看着像脚手架不像房子。
	# 最后定成「墙上一圈实心屋面 + 一道房脊梁」，里屋露天。
	var roof_col := _mat(Color(pal["roof"]), 0.95)
	var roof_home := _mat(Color(pal.get("roof_home", pal["roof"])), 0.95)
	for hi in range(sim.houses.size()):
		var r: Rect2i = sim.houses[hi]
		# 自定义房子不套这套 1 米的屋檐 + 房脊梁 ——
		# 房脊横在屋子正中，俯视会把屋里挡得看不见。
		# 它的屋檐由 _make_custom_fine 按 10cm 细画。
		if sim.custom_house_idx.has(hi):
			continue
		# 第一栋是主屋 —— 玩家自己的家。屋顶颜色不一样，一眼认得出。
		var rcol: StandardMaterial3D = roof_home if hi == 0 else roof_col
		# 门和房子是一一对应的（_carve_house 里一起 append 的）
		var dcell := Vector2i(-99, -99)
		if hi < sim.house_doors.size():
			dcell = sim.house_doors[hi]
		var cx := r.position.x + r.size.x * 0.5
		var cz := r.position.y + r.size.y * 0.5
		var w := float(r.size.x)
		var d := float(r.size.y)
		var along_x := w >= d

		# 屋顶：只盖住「墙那一圈」，中间的里屋是敞着的。
		#
		# 试过整片斜板 —— 俯视全糊住，屋里看不见，室内建造等于没做。
		# 试过细椽子 —— 倒是不挡了，可满屋竖杠，像脚手架不像房子。
		# 最后定成这样：墙顶上一圈实心屋面（从外面看就是屋檐 + 房脊），
		# 里屋露天 —— 屋里摆了什么一眼看得见，屋里的人和丧尸也看得见。
		var ov := 0.15
		# 四条檐面 —— 每段都单独建网格，见 _add_box() 的注释。
		# 门在哪儿，那条檐就断开一截：屋面破个口子，俯视一眼认得出这是门。
		var xa := cx - w * 0.5 - ov
		var xb := cx + w * 0.5 + ov
		var za := cz - d * 0.5 + 0.85
		var zb := cz + d * 0.5 - 0.85
		# 南北两条檐（沿 X 铺）
		for sgn: float in [-1.0, 1.0]:
			var zc := cz + sgn * (d * 0.5 - 0.35)
			var gap := -999.0
			if dcell.x > -90:
				if sgn < 0.0 and dcell.y == r.position.y:
					gap = float(dcell.x) + 0.5
				elif sgn > 0.0 and dcell.y == r.position.y + r.size.y - 1:
					gap = float(dcell.x) + 0.5
			for seg in _eave_segs(xa, xb, gap):
				_add_box(world, Vector3(seg.y - seg.x, 0.18, 1.0),
					Vector3((seg.x + seg.y) * 0.5, hh + 0.10, zc), rcol)
		# 东西两条檐（沿 Z 铺）
		for sgn: float in [-1.0, 1.0]:
			var xc := cx + sgn * (w * 0.5 - 0.35)
			var gap := -999.0
			if dcell.x > -90:
				if sgn < 0.0 and dcell.x == r.position.x:
					gap = float(dcell.y) + 0.5
				elif sgn > 0.0 and dcell.x == r.position.x + r.size.x - 1:
					gap = float(dcell.y) + 0.5
			for seg in _eave_segs(za, zb, gap):
				_add_box(world, Vector3(1.0, 0.18, seg.y - seg.x),
					Vector3(xc, hh + 0.10, (seg.x + seg.y) * 0.5), rcol)
		# 房脊：沿长边那一轴，一道梁
		var ridge := BoxMesh.new()
		if along_x:
			ridge.size = Vector3(w + 0.3, 0.20, 0.34)
		else:
			ridge.size = Vector3(0.34, 0.20, d + 0.3)
		_add(world, ridge, Vector3(cx, hh + 0.30, cz), rcol)
	# 门框：两根立柱 + 一根过梁。门在哪儿一眼就看得出来。
	var post := BoxMesh.new()
	post.size = Vector3(0.16, hh, 0.16)
	var wood_dark := _mat(Color(0.36, 0.26, 0.16), 0.95)
	for i in range(sim.door_frames.size()):
		var dfr: Dictionary = sim.door_frames[i]
		# 自定义房子的门只有 10cm 宽，用 1 米的门框去套会整个错位。
		# 它的门框在 _make_custom_fine 里按细格位置画。
		if bool(dfr.get("fine", false)):
			continue
		var dp := Vector2i(int(dfr["x"]), int(dfr["y"]))
		var east_west := bool(dfr.get("hw", false))
		var px := float(dp.x) + 0.5
		var pz := float(dp.y) + 0.5
		var lintel := BoxMesh.new()
		if east_west:
			# 门开在东西边 → 门洞朝 x，两根立柱立在 z 两侧
			_add(world, post, Vector3(px, hh * 0.5, pz - 0.42), wood_dark)
			_add(world, post, Vector3(px, hh * 0.5, pz + 0.42), wood_dark)
			lintel.size = Vector3(0.16, 0.16, 1.0)
			_add(world, lintel, Vector3(px, hh, pz), wood_dark)
		else:
			_add(world, post, Vector3(px - 0.42, hh * 0.5, pz), wood_dark)
			_add(world, post, Vector3(px + 0.42, hh * 0.5, pz), wood_dark)
			lintel.size = Vector3(1.0, 0.16, 0.16)
			_add(world, lintel, Vector3(px, hh, pz), wood_dark)


## 第 i 道门属于哪栋房子
func _house_rect_of_door(i: int) -> Rect2i:
	if i < 0 or i >= sim.house_doors.size() or i >= sim.houses.size():
		return Rect2i()
	return sim.houses[i]


## 把某一类障碍塞进一个 MultiMesh
## emit = 自发光强度。树太黑会变成一个个洞，加一点点让它看得出是树。
func _make_obs_multimesh(mesh: Mesh, kind: int, col: Color, y_off: float, _pad: float, emit := 0.0) -> MultiMeshInstance3D:
	var skip: Dictionary = {}
	for p in sim.props:
		skip[int(p["x"]) + int(p["y"]) * sim.map_w] = true

	var n := 0
	for gy in sim.map_h:
		for gx in sim.map_w:
			var idx := gy * sim.map_w + gx
			if sim.grid[idx] != 1 or sim.obs_kind[idx] != kind or skip.has(idx):
				continue
			n += 1
	if n == 0:
		return null

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = n

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.95
	mat.albedo_color = Color(1, 1, 1)
	if emit > 0.0:
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = emit

	var i := 0
	for gy in sim.map_h:
		for gx in sim.map_w:
			var idx := gy * sim.map_w + gx
			if sim.grid[idx] != 1 or sim.obs_kind[idx] != kind or skip.has(idx):
				continue
			mm.set_instance_transform(i, Transform3D(Basis(), Vector3(gx + 0.5, y_off, gy + 0.5)))
			var c := col.lightened(rng.randf_range(0.0, 0.10))
			mm.set_instance_color(i, c)
			i += 1

	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	world.add_child(mi)
	return mi


## 树和废料堆会被采掉 —— 采完得真的从画面上消失。
##
## MultiMesh 是开局一次性建好的，砍掉一棵树不会自动少一株，
## 所以砍完要重建这一类障碍。重建就是重扫一遍网格，代价很小（几百个实例）。
func _rebuild_obs(kind: int) -> void:
	var pal: Dictionary = tune["obs"]
	if kind == sim.OK_TREE:
		if tree_mm != null:
			tree_mm.queue_free()
		tree_mm = _make_obs_multimesh(tree_mesh, sim.OK_TREE, Color(pal["tree"]), 0.0, 0.0, 0.10)
	elif kind == sim.OK_SCRAP:
		if scrap_mm != null:
			scrap_mm.queue_free()
		scrap_mm = _make_obs_multimesh(scrap_mesh, sim.OK_SCRAP, Color(pal["scrap"]), 0.0, 0.0)


## 村里的零碎：水井、稻草人、拖拉机、石磨、晾衣绳、板车
func _make_props() -> void:
	for p in sim.props:
		var e: Dictionary = p
		var at := Vector3(float(e["x"]) + 0.5, 0.0, float(e["y"]) + 0.5)
		var node := Node3D.new()
		node.position = at
		node.rotation.y = float(e.get("rot", rng.randf_range(0.0, TAU)))
		world.add_child(node)
		match String(e["kind"]):
			"well":
				_make_prop_well(node)
			"scarecrow":
				_make_prop_scarecrow(node)
			"tractor":
				_make_prop_tractor(node)
			"mill":
				_make_prop_mill(node)
			"cart":
				_make_prop_cart(node)


func _make_prop_well(parent: Node3D) -> void:
	var stone := _mat(Color(0.38, 0.36, 0.32), 0.95)
	var wood := _mat(Color(0.34, 0.24, 0.15), 0.95)
	var ring := CylinderMesh.new()
	ring.top_radius = 0.44
	ring.bottom_radius = 0.50
	ring.height = 0.50
	ring.radial_segments = 10
	_add(parent, ring, Vector3(0, 0.25, 0), stone)
	for sx in [-0.36, 0.36]:
		var post := BoxMesh.new()
		post.size = Vector3(0.08, 1.0, 0.08)
		_add(parent, post, Vector3(sx, 0.5, 0), wood)
	var roof := BoxMesh.new()
	roof.size = Vector3(1.0, 0.08, 0.7)
	_add(parent, roof, Vector3(0, 1.02, 0), wood)


func _make_prop_scarecrow(parent: Node3D) -> void:
	var wood := _mat(Color(0.36, 0.28, 0.18), 0.95)
	var cloth := _mat(Color(0.52, 0.45, 0.30), 0.95)
	var pole := BoxMesh.new()
	pole.size = Vector3(0.08, 1.5, 0.08)
	_add(parent, pole, Vector3(0, 0.75, 0), wood)
	var arms := BoxMesh.new()
	arms.size = Vector3(1.0, 0.08, 0.08)
	_add(parent, arms, Vector3(0, 1.15, 0), wood)
	var body := BoxMesh.new()
	body.size = Vector3(0.44, 0.5, 0.16)
	_add(parent, body, Vector3(0, 0.95, 0), cloth)
	var head := SphereMesh.new()
	head.radius = 0.16
	head.height = 0.32
	head.radial_segments = 7
	head.rings = 4
	_add(parent, head, Vector3(0, 1.38, 0), cloth)


func _make_prop_tractor(parent: Node3D) -> void:
	var body := _mat(Color(0.30, 0.16, 0.12), 0.7)
	var iron := _mat(Color(0.14, 0.13, 0.13), 0.6)
	var hull := BoxMesh.new()
	hull.size = Vector3(0.85, 0.45, 1.5)
	_add(parent, hull, Vector3(0, 0.45, 0), body)
	var seat := BoxMesh.new()
	seat.size = Vector3(0.5, 0.35, 0.45)
	_add(parent, seat, Vector3(0, 0.82, 0.2), iron)
	var wheel := CylinderMesh.new()
	wheel.top_radius = 0.32
	wheel.bottom_radius = 0.32
	wheel.height = 0.2
	wheel.radial_segments = 10
	for sx in [-0.44, 0.44]:
		var wm := _add(parent, wheel, Vector3(sx, 0.32, -0.15), iron)
		wm.rotation.z = PI * 0.5


func _make_prop_mill(parent: Node3D) -> void:
	var stone := _mat(Color(0.40, 0.38, 0.34), 0.95)
	var m := CylinderMesh.new()
	m.top_radius = 0.46
	m.bottom_radius = 0.50
	m.height = 0.36
	m.radial_segments = 12
	_add(parent, m, Vector3(0, 0.18, 0), stone)
	var top := CylinderMesh.new()
	top.top_radius = 0.22
	top.bottom_radius = 0.34
	top.height = 0.22
	top.radial_segments = 10
	_add(parent, top, Vector3(0, 0.45, 0), stone)


func _make_prop_cart(parent: Node3D) -> void:
	var wood := _mat(Color(0.35, 0.26, 0.17), 0.95)
	var bed := BoxMesh.new()
	bed.size = Vector3(0.8, 0.30, 1.3)
	_add(parent, bed, Vector3(0, 0.55, 0), wood)
	var pole := BoxMesh.new()
	pole.size = Vector3(0.07, 0.07, 0.9)
	_add(parent, pole, Vector3(0, 0.45, 0.95), wood)
	var wheel := CylinderMesh.new()
	wheel.top_radius = 0.34
	wheel.bottom_radius = 0.34
	wheel.height = 0.12
	wheel.radial_segments = 10
	for sx in [-0.42, 0.42]:
		var wm := _add(parent, wheel, Vector3(sx, 0.34, 0.1), wood)
		wm.rotation.z = PI * 0.5


# ══════════════════════════════════════════════════════════
#  工事位 / 建造物 / 料堆
#
#  营地里随便建，但只能建在营地半径内。
#  建造物不能进 MultiMesh —— MultiMesh 建好就固定了，
#  而工事是随时建、随时被丧尸啃掉的，得能单独增删。
# ══════════════════════════════════════════════════════════

func _make_build_zone() -> void:
	# 建造范围取消了 —— 原来那圈「营地黄线」画出来会骗人，
	# 好像出了这个圈就不能盖。
	# 改成标出**你自己家的院子**：这是你的地盘，不是建造边界。
	var yp := int(tune["village"].get("yard_pad", 2))
	var hr := sim.main_house
	if hr.size == Vector2i.ZERO:
		hr = Rect2i(int(sim.camp.x) - 6, int(sim.camp.y) - 6, 12, 12)
	var x0 := float(hr.position.x) - float(yp)
	var y0 := float(hr.position.y) - float(yp)
	var x1 := float(hr.position.x + hr.size.x) + float(yp)
	var y1 := float(hr.position.y + hr.size.y) + float(yp)
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(0.86, 0.78, 0.52, 0.30)
	rm.emission_enabled = true
	rm.emission = Color(0.55, 0.46, 0.26)
	rm.emission_energy_multiplier = 1.0
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	radius_ring = Node3D.new()
	world.add_child(radius_ring)
	var seg := 0.10
	for spec in [[x0, y0, x1 - x0, seg], [x0, y1 - seg, x1 - x0, seg],
			[x0, y0, seg, y1 - y0], [x1 - seg, y0, seg, y1 - y0]]:
		var bar := BoxMesh.new()
		bar.size = Vector3(spec[2], 0.04, spec[3])
		var bi := _add(radius_ring, bar,
			Vector3(spec[0] + spec[2] * 0.5, 0.075, spec[1] + spec[3] * 0.5), rm)
		bi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# 鼠标指着的那一格的框
	hover_marker = Node3D.new()
	hover_marker.visible = false
	world.add_child(hover_marker)
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.85, 1.0, 0.88, 0.95)
	fm.emission_enabled = true
	fm.emission = Color(0.45, 0.95, 0.75)
	fm.emission_energy_multiplier = 2.6
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for spec in [[-0.46, 0.0, 0.92, 0.05, 0.05], [0.46, 0.0, 0.92, 0.05, 0.05],
			[0.0, -0.46, 0.05, 0.05, 0.92], [0.0, 0.46, 0.05, 0.05, 0.92]]:
		var bar := BoxMesh.new()
		bar.size = Vector3(spec[2], spec[3], spec[4])
		var bi := _add(hover_marker, bar, Vector3(spec[0], 0.10, spec[1]), fm)
		bi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hover_marker.set_meta("mat", fm)


func _make_building(kind: String) -> Node3D:
	var root := Node3D.new()
	world.add_child(root)
	var wood := _mat(Color(0.34, 0.25, 0.16), 0.95)
	var wood2 := _mat(Color(0.42, 0.32, 0.20), 0.95)
	var iron := _mat(Color(0.34, 0.31, 0.28), 0.55)
	var stone := _mat(Color(0.36, 0.35, 0.32), 0.95)

	match kind:
		"spike":
			# 四根削尖的木桩，斜插在地上
			var stake := CylinderMesh.new()
			stake.top_radius = 0.015
			stake.bottom_radius = 0.07
			stake.height = 0.95
			stake.radial_segments = 5
			for k in range(4):
				var a := float(k) * TAU / 4.0 + 0.4
				var sp := _add(root, stake, Vector3(cos(a) * 0.22, 0.42, sin(a) * 0.22), wood2)
				sp.rotation = Vector3(sin(a) * 0.32, 0.0, -cos(a) * 0.32)
			var base := BoxMesh.new()
			base.size = Vector3(0.78, 0.10, 0.78)
			_add(root, base, Vector3(0, 0.05, 0), wood)
		"barricade":
			# 三根横梁 + 一块斜插的铁皮
			for k in range(3):
				var beam := BoxMesh.new()
				beam.size = Vector3(0.95, 0.13, 0.13)
				_add(root, beam, Vector3(0, 0.22 + float(k) * 0.30, 0.0), wood)
			var sheet := BoxMesh.new()
			sheet.size = Vector3(0.06, 0.95, 0.85)
			var sh := _add(root, sheet, Vector3(0.34, 0.48, 0.0), iron)
			sh.rotation.x = 0.16
		"trap":
			# 一片踩平的土坑 + 几根朝上的铁片
			var hole := BoxMesh.new()
			hole.size = Vector3(0.9, 0.03, 0.9)
			_add(root, hole, Vector3(0, 0.02, 0), _mat(Color(0.10, 0.08, 0.06), 1.0))
			var nail := CylinderMesh.new()
			nail.top_radius = 0.012
			nail.bottom_radius = 0.03
			nail.height = 0.22
			nail.radial_segments = 4
			for k in range(7):
				var a := float(k) * TAU / 7.0
				var d := 0.12 + 0.16 * float(k % 3)
				_add(root, nail, Vector3(cos(a) * d, 0.12, sin(a) * d), iron)
		"brazier":
			# 石圈 + 火
			var ring := CylinderMesh.new()
			ring.top_radius = 0.34
			ring.bottom_radius = 0.42
			ring.height = 0.26
			ring.radial_segments = 9
			_add(root, ring, Vector3(0, 0.13, 0), stone)
			for k in range(4):
				var a := float(k) * TAU / 4.0 + 0.7
				var leg := BoxMesh.new()
				leg.size = Vector3(0.07, 0.34, 0.07)
				_add(root, leg, Vector3(cos(a) * 0.24, 0.17, sin(a) * 0.24), iron)
			var fire := SphereMesh.new()
			fire.radius = 0.20
			fire.height = 0.40
			fire.radial_segments = 8
			fire.rings = 5
			var fm := StandardMaterial3D.new()
			fm.albedo_color = Color(1.0, 0.62, 0.22)
			fm.emission_enabled = true
			fm.emission = Color(1.0, 0.55, 0.16)
			fm.emission_energy_multiplier = 3.4
			fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			var fmesh := _add(root, fire, Vector3(0, 0.44, 0), fm)
			fmesh.set_meta("flame", true)
			fmesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var lt := OmniLight3D.new()
			lt.light_color = Color(1.0, 0.66, 0.32)
			lt.light_energy = float(bdef.get("brazier", {}).get("light", 8.0))
			lt.omni_range = 9.0
			lt.position = Vector3(0, 0.7, 0)
			root.add_child(lt)
			root.set_meta("light", lt)
			root.set_meta("flame", fmesh)
		"shelf":
			# 靠墙的木架子：四根立柱 + 两层横板，板上堆着料
			for sx in [-0.32, 0.32]:
				for sz in [-0.26, 0.26]:
					var leg2 := BoxMesh.new()
					leg2.size = Vector3(0.09, 1.25, 0.09)
					_add(root, leg2, Vector3(sx, 0.62, sz), wood)
			for k in range(2):
				var plank := BoxMesh.new()
				plank.size = Vector3(0.78, 0.07, 0.62)
				_add(root, plank, Vector3(0, 0.42 + float(k) * 0.56, 0), wood2)
			# 架子上囤的料
			var crate := BoxMesh.new()
			crate.size = Vector3(0.26, 0.20, 0.26)
			_add(root, crate, Vector3(-0.17, 0.56, 0.0), wood2)
			_add(root, crate, Vector3(0.19, 0.56, -0.12), iron)
			var sack := SphereMesh.new()
			sack.radius = 0.15
			sack.height = 0.28
			sack.radial_segments = 6
			sack.rings = 4
			_add(root, sack, Vector3(0.05, 1.07, 0.0), _mat(Color(0.52, 0.45, 0.30), 0.95))
		"doorbar":
			# 顶在门框上的横木 + 两根斜撑
			var bar2 := BoxMesh.new()
			bar2.size = Vector3(1.0, 0.16, 0.20)
			_add(root, bar2, Vector3(0, 1.05, 0.0), wood)
			for sx2 in [-0.38, 0.38]:
				var brace := BoxMesh.new()
				brace.size = Vector3(0.12, 0.85, 0.12)
				var bi2 := _add(root, brace, Vector3(sx2, 0.58, 0.0), wood2)
				bi2.rotation.z = -0.28 if sx2 < 0.0 else 0.28
			var nail2 := CylinderMesh.new()
			nail2.top_radius = 0.03
			nail2.bottom_radius = 0.03
			nail2.height = 0.22
			nail2.radial_segments = 5
			for k in range(3):
				var nx := -0.3 + float(k) * 0.3
				var nm := _add(root, nail2, Vector3(nx, 1.05, 0.12), iron)
				nm.rotation.x = PI * 0.5
		"ballista":
			# 木架 + 铁弩臂 + 一支待发的弩箭
			var frame := BoxMesh.new()
			frame.size = Vector3(0.16, 0.52, 0.90)
			_add(root, frame, Vector3(0, 0.30, 0.0), wood)
			var base2 := BoxMesh.new()
			base2.size = Vector3(0.72, 0.12, 0.72)
			_add(root, base2, Vector3(0, 0.06, 0.0), wood)
			var arm := BoxMesh.new()
			arm.size = Vector3(0.86, 0.07, 0.11)
			_add(root, arm, Vector3(0, 0.62, 0.0), wood2)
			var bow := BoxMesh.new()
			bow.size = Vector3(0.09, 0.09, 0.52)
			_add(root, bow, Vector3(0, 0.62, 0.0), iron)
			var bolt := CylinderMesh.new()
			bolt.top_radius = 0.018
			bolt.bottom_radius = 0.028
			bolt.height = 0.66
			bolt.radial_segments = 5
			var bm := _add(root, bolt, Vector3(0, 0.68, 0.30), iron)
			bm.rotation.x = PI * 0.5
		"bedroll":
			# 一卷干草：躺着的草捆 + 边上的一条旧毯子
			var roll := CylinderMesh.new()
			roll.top_radius = 0.22
			roll.bottom_radius = 0.22
			roll.height = 0.86
			roll.radial_segments = 8
			var rm2 := _add(root, roll, Vector3(0, 0.22, 0), _mat(Color(0.62, 0.54, 0.31), 0.95))
			rm2.rotation.x = PI * 0.5
			var blanket := BoxMesh.new()
			blanket.size = Vector3(0.62, 0.06, 0.44)
			_add(root, blanket, Vector3(0, 0.08, 0.06), _mat(Color(0.34, 0.30, 0.26), 0.95))
		"toolbox":
			# 一只铁皮工具箱，开着一条缝，里头露出几件零碎
			var tbx := BoxMesh.new()
			tbx.size = Vector3(0.58, 0.28, 0.34)
			_add(root, tbx, Vector3(0, 0.14, 0), iron)
			var lid := BoxMesh.new()
			lid.size = Vector3(0.58, 0.05, 0.34)
			var lm2 := _add(root, lid, Vector3(0, 0.30, -0.07), _mat(Color(0.26, 0.25, 0.24), 0.7))
			lm2.rotation.x = -0.35
			var gear := CylinderMesh.new()
			gear.top_radius = 0.09
			gear.bottom_radius = 0.09
			gear.height = 0.05
			gear.radial_segments = 8
			var gm := _add(root, gear, Vector3(-0.14, 0.30, 0.05), _mat(Color(0.52, 0.50, 0.44), 0.6))
			gm.rotation.x = PI * 0.5
			_add(root, gear, Vector3(0.12, 0.30, 0.02), _mat(Color(0.40, 0.38, 0.33), 0.6))
		"irongate":
			# 整块铁皮 + 两根铰链柱，比门闩粗一圈
			var sheet2 := BoxMesh.new()
			sheet2.size = Vector3(0.10, 1.55, 0.95)
			_add(root, sheet2, Vector3(0, 0.80, 0), _mat(Color(0.32, 0.31, 0.30), 0.6))
			for sy2 in [-0.62, 0.62]:
				var hinge := BoxMesh.new()
				hinge.size = Vector3(0.18, 0.16, 0.16)
				_add(root, hinge, Vector3(0, 0.80 + sy2, -0.42), iron)
			var bar3 := BoxMesh.new()
			bar3.size = Vector3(0.16, 0.14, 0.95)
			_add(root, bar3, Vector3(0, 0.16, 0), iron)
		"firemine":
			# 埋在土里的一颗雷：只露出一点顶，外加一圈可疑的浮土
			var dome := SphereMesh.new()
			dome.radius = 0.17
			dome.height = 0.22
			dome.radial_segments = 8
			dome.rings = 4
			_add(root, dome, Vector3(0, 0.06, 0), _mat(Color(0.30, 0.27, 0.22), 0.6))
			var ring2 := TorusMesh.new()
			ring2.inner_radius = 0.20
			ring2.outer_radius = 0.30
			var rm3 := _add(root, ring2, Vector3(0, 0.03, 0), _mat(Color(0.46, 0.40, 0.30), 0.95))
			rm3.rotation.x = PI * 0.5
			var pin := CylinderMesh.new()
			pin.top_radius = 0.02
			pin.bottom_radius = 0.02
			pin.height = 0.16
			pin.radial_segments = 5
			_add(root, pin, Vector3(0, 0.17, 0), _mat(Color(0.55, 0.30, 0.22), 0.6))
	root.set_meta("kind", kind)
	return root


## 工地：脚手架 + 地面上的黄区 + 头顶一排进度格。
## 进度格从左到右一个个亮起来 —— 一眼看出「还差几格」。
func _make_site() -> Node3D:
	var root := Node3D.new()
	world.add_child(root)

	var pole := BoxMesh.new()
	pole.size = Vector3(0.07, 1.15, 0.07)
	var wood := _mat(Color(0.46, 0.36, 0.23), 0.95)
	for spec in [[-0.38, -0.38, 0.16], [0.38, -0.38, -0.16], [-0.38, 0.38, -0.16], [0.38, 0.38, 0.16]]:
		var p := _add(root, pole, Vector3(spec[0], 0.55, spec[1]), wood)
		p.rotation = Vector3(spec[2], 0.0, spec[2])

	# 地上一块黄区：这一格正在施工
	var patch := BoxMesh.new()
	patch.size = Vector3(0.92, 0.02, 0.92)
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.95, 0.72, 0.25, 0.55)
	pm.emission_enabled = true
	pm.emission = Color(0.95, 0.68, 0.22)
	pm.emission_energy_multiplier = 0.8
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var pi := _add(root, patch, Vector3(0, 0.06, 0), pm)
	pi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# 头顶 8 格进度条 —— 改在 HUD 上画。
	# 3D 小方块在俯视角下会被透视压扁、又小得只有几个像素，等于看不见。
	# 这里只留脚手架和地面黄区：黄区会随着工程推进一点点填满。

	root.set_meta("kind", "site")
	root.set_meta("patch", pi)
	return root


## 地面那块黄区：颜色表示「能不能推进」（黄=在推进，红=停工了），
## 大小表示「推进到哪儿了」（越接近完工，黄区越满）。
func _site_warn(node: Node3D, near: bool, prog: float) -> void:
	if not node.has_meta("patch"):
		return
	var mi := node.get_meta("patch") as MeshInstance3D
	var mat := mi.material_override as StandardMaterial3D
	if mat == null:
		return
	# 0.42 起跳 —— 太小了刚开工就看不见这块黄区
	var k := 0.42 + 0.58 * clampf(prog, 0.0, 1.0)
	mi.scale = Vector3(k, 1.0, k)
	if near:
		mat.albedo_color = Color(0.95, 0.72, 0.25, 0.55)
		mat.emission = Color(0.95, 0.68, 0.22)
	else:
		mat.albedo_color = Color(0.95, 0.30, 0.22, 0.55)
		mat.emission = Color(0.95, 0.22, 0.15)


func _make_resource(kind: String) -> Node3D:
	var root := Node3D.new()
	world.add_child(root)
	if kind == "wood":
		var log := CylinderMesh.new()
		log.top_radius = 0.10
		log.bottom_radius = 0.10
		log.height = 0.78
		log.radial_segments = 7
		for k in range(5):
			var lm := _add(root, log, Vector3(rng.randf_range(-0.18, 0.18), 0.11 + float(k / 3) * 0.17,
				rng.randf_range(-0.18, 0.18)), _mat(Color(0.40, 0.30, 0.19), 0.95))
			lm.rotation = Vector3(PI * 0.5, rng.randf_range(0.0, PI), 0.0)
	elif kind == "parts":
		# 零件：几枚轴承 + 一段弯铁
		var bear := CylinderMesh.new()
		bear.top_radius = 0.11
		bear.bottom_radius = 0.11
		bear.height = 0.07
		bear.radial_segments = 8
		var steel := _mat(Color(0.56, 0.55, 0.50), 0.5)
		for k in range(3):
			var bm2 := _add(root, bear, Vector3(rng.randf_range(-0.18, 0.18), 0.06 + float(k / 2) * 0.10,
				rng.randf_range(-0.18, 0.18)), steel)
			bm2.rotation = Vector3(rng.randf_range(-0.4, 0.4), rng.randf_range(0.0, PI), 0.0)
		var spr := BoxMesh.new()
		spr.size = Vector3(0.34, 0.06, 0.07)
		var sm2 := _add(root, spr, Vector3(0.06, 0.16, -0.08), _mat(Color(0.44, 0.42, 0.38), 0.6))
		sm2.rotation.y = 0.7
	else:
		var junk := BoxMesh.new()
		junk.size = Vector3(0.30, 0.22, 0.26)
		var rust := _mat(Color(0.40, 0.31, 0.25), 0.7)
		for k in range(4):
			var jm := _add(root, junk, Vector3(rng.randf_range(-0.22, 0.22), 0.12 + float(k / 2) * 0.20,
				rng.randf_range(-0.22, 0.22)), rust)
			jm.rotation.y = rng.randf_range(0.0, PI)
	root.set_meta("kind", kind)
	return root

func _make_pools() -> void:
	m_unit = SphereMesh.new()
	m_unit.radius = 0.5
	m_unit.height = 1.0
	m_unit.radial_segments = 6
	m_unit.rings = 3

	# 血点
	for _i in range(int(fx_cfg["part_max"])):
		var n := MeshInstance3D.new()
		n.mesh = m_unit
		n.material_override = _mat(Color(0.4, 0.05, 0.05), 0.9)
		n.visible = false
		world.add_child(n)
		partview.append(n)
		partfree.append(n)

	# 地面血迹：一张现画的径向透明贴图，铺在片子上。比方块好看得多。
	var img := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var ddx := (float(x) - 31.5) / 31.5
			var ddy := (float(y) - 31.5) / 31.5
			var a := pow(clampf(1.0 - sqrt(ddx * ddx + ddy * ddy), 0.0, 1.0), 0.6)
			img.set_pixel(x, y, Color(0.30, 0.03, 0.04, a * 0.92))
	var blood_mat := _mat(Color(1, 1, 1), 1.0)
	blood_mat.albedo_texture = ImageTexture.create_from_image(img)
	blood_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	blood_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	for _i in range(int(fx_cfg["blood_max"])):
		var n := MeshInstance3D.new()
		n.mesh = quad
		n.material_override = blood_mat
		n.rotation.x = -PI * 0.5
		n.rotation.z = rng.randf_range(0.0, TAU)
		n.visible = false
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		world.add_child(n)
		decalview.append(n)
		decalfree.append(n)

	# 曳光
	var bar := BoxMesh.new()
	bar.size = Vector3(0.035, 0.035, 1.0)
	for _i in range(int(fx_cfg["tracer_max"])):
		var n := MeshInstance3D.new()
		n.mesh = bar
		n.material_override = _mat(Color(1.0, 0.85, 0.55), 0.2)
		(n.material_override as StandardMaterial3D).emission_enabled = true
		(n.material_override as StandardMaterial3D).emission = Color(1.0, 0.75, 0.35)
		(n.material_override as StandardMaterial3D).emission_energy_multiplier = 3.0
		n.visible = false
		world.add_child(n)
		traceview.append(n)
		tracefree.append(n)


func _make_player() -> void:
	hero = Node3D.new()
	world.add_child(hero)

	hero_pivot = Node3D.new()
	hero.add_child(hero_pivot)

	var jacket := _mat(Color(0.30, 0.38, 0.50), 0.8)
	var skin := _mat(Color(0.68, 0.55, 0.44), 0.9)
	var pants := _mat(Color(0.22, 0.23, 0.27), 0.9)
	var steel := _mat(Color(0.20, 0.20, 0.23), 0.5)

	var body := CapsuleMesh.new()
	body.radius = 0.27
	body.height = 1.08
	hero_body = _add(hero, body, Vector3(0, 0.82, 0), jacket)

	var head := SphereMesh.new()
	head.radius = 0.21
	head.height = 0.42
	head.radial_segments = 10
	head.rings = 6
	hero_head = _add(hero, head, Vector3(0, 1.48, 0), skin)

	var leg := BoxMesh.new()
	leg.size = Vector3(0.15, 0.62, 0.17)
	hero_legL = _add(hero, leg, Vector3(-0.13, 0.31, 0), pants)
	hero_legR = _add(hero, leg, Vector3(0.13, 0.31, 0), pants)

	# 脚下一圈光环。暗场里最要紧的不是好看，是随时找得到自己。
	var ring := TorusMesh.new()
	ring.inner_radius = 0.52
	ring.outer_radius = 0.68
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(0.62, 0.80, 1.0, 0.9)
	rm.emission_enabled = true
	rm.emission = Color(0.50, 0.72, 1.0)
	rm.emission_energy_multiplier = 2.2
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hero_ring_mat = rm
	var rmi := _add(hero, ring, Vector3(0, 0.035, 0), rm)
	rmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var arm := BoxMesh.new()
	arm.size = Vector3(0.13, 0.52, 0.14)
	hero_armL = _add(hero_pivot, arm, Vector3(-0.26, 1.05, -0.16), jacket)
	hero_armR = _add(hero_pivot, arm, Vector3(0.26, 1.05, -0.22), jacket)

	# 手上那把。挥砍动画绕这个节点转。
	wep_pivot = Node3D.new()
	wep_pivot.position = Vector3(0, 1.06, 0)
	hero_pivot.add_child(wep_pivot)
	_make_weapon_meshes(steel)

	# 手电：末日里唯一看得清的东西
	torch = SpotLight3D.new()
	torch.light_color = Color(0.86, 0.90, 1.0)
	torch.light_energy = float(light_cfg["torch_energy"])
	torch.spot_range = float(light_cfg["torch_range"])
	torch.spot_angle = float(light_cfg["torch_angle"])
	torch.spot_angle_attenuation = float(light_cfg["torch_atten"])
	# 衰减系数越小，光池铺得越开。手电是夜里唯一能看见的东西，
	# 光池太窄等于睁眼瞎。
	torch.spot_attenuation = 0.9
	torch.shadow_enabled = true
	# 注意：SpotLight3D 没有 shadow_max_distance（那是平行光的属性）。
	# 聚光的投影范围跟着 spot_range 走，别照着平行光抄。
	torch.position = Vector3(0.13, 1.30, -0.3)
	hero_pivot.add_child(torch)

	muzzle_light = OmniLight3D.new()
	muzzle_light.light_color = Color(1.0, 0.86, 0.60)
	muzzle_light.light_energy = 0.0
	muzzle_light.omni_range = 7.0
	muzzle_light.position = Vector3(0.13, 1.06, -0.75)
	hero_pivot.add_child(muzzle_light)


# ══════════════════════════════════════════════════════════
#  手上那把：四种武器四种模型，节点都建好，只切可见性
# ══════════════════════════════════════════════════════════

func _make_weapon_meshes(steel: StandardMaterial3D) -> void:
	var wood := _mat(Color(0.28, 0.19, 0.12), 0.9)
	var bright := _mat(Color(0.42, 0.43, 0.47), 0.35)
	var dark := _mat(Color(0.13, 0.13, 0.15), 0.6)

	# 长刀：长，而且是长刀该有的样子 —— 单刃、略宽、握在偏前
	var blade := BoxMesh.new()
	blade.size = Vector3(0.045, 0.13, 0.86)
	var kroot := Node3D.new()
	# 注意：_add() 自己就 add_child 了，外面不要再套一层
	_add(kroot, blade, Vector3(0.17, 0.01, -0.56), bright)
	var khilt := BoxMesh.new()
	khilt.size = Vector3(0.055, 0.07, 0.20)
	_add(kroot, khilt, Vector3(0.17, 0.01, -0.07), wood)
	var guard := BoxMesh.new()
	guard.size = Vector3(0.10, 0.05, 0.05)
	_add(kroot, guard, Vector3(0.17, 0.01, -0.18), dark)
	wep_nodes["blade"] = kroot

	# 钢管：更长更细，能抻出去
	var pipe := CylinderMesh.new()
	pipe.top_radius = 0.05
	pipe.bottom_radius = 0.05
	pipe.height = 1.90
	pipe.radial_segments = 6
	var proot := Node3D.new()
	var pmesh := _add(proot, pipe, Vector3(0.19, 0.02, -0.82), bright)
	pmesh.rotation.x = PI * 0.5
	wep_nodes["pipe"] = proot

	# 手枪
	var pis := BoxMesh.new()
	pis.size = Vector3(0.085, 0.15, 0.42)
	var sroot := Node3D.new()
	_add(sroot, pis, Vector3(0.14, 0.02, -0.34), dark)
	var grip := BoxMesh.new()
	grip.size = Vector3(0.07, 0.19, 0.10)
	_add(sroot, grip, Vector3(0.14, -0.10, -0.17), wood)
	wep_nodes["pistol"] = sroot

	# 霰弹枪：粗管 + 托
	var shot := Node3D.new()
	var barrel := CylinderMesh.new()
	barrel.top_radius = 0.055
	barrel.bottom_radius = 0.055
	barrel.height = 0.86
	barrel.radial_segments = 8
	var bmesh := _add(shot, barrel, Vector3(0.16, 0.04, -0.46), dark)
	bmesh.rotation.x = PI * 0.5
	var stock := BoxMesh.new()
	stock.size = Vector3(0.08, 0.13, 0.40)
	_add(shot, stock, Vector3(0.16, -0.02, 0.06), wood)
	wep_nodes["shotgun"] = shot

	for id in wep_nodes.keys():
		var n: Node3D = wep_nodes[id]
		n.visible = false
		wep_pivot.add_child(n)


# ══════════════════════════════════════════════════════════
#  丧尸节点
# ══════════════════════════════════════════════════════════

func _make_zombie(type_id: String) -> Node3D:
	var d: Dictionary = zdef[type_id]
	var s := float(d["scale"])
	var col := Color(d["col"])
	var flesh := _mat(col, 0.92)
	var dark := _mat(col.darkened(0.35), 0.95)

	var root := Node3D.new()
	world.add_child(root)

	var body := CapsuleMesh.new()
	body.radius = 0.25 * s
	body.height = 1.02 * s
	var b := _add(root, body, Vector3(0, 0.78 * s, 0), flesh)
	root.set_meta("body", b)
	root.set_meta("body_mat", flesh)
	root.set_meta("body_col", col)

	# 头要小、且明显探在身体前面 —— 视觉必须和 sim.gd 里的头判一致，
	# 否则玩家看着自己打中了，判定却说没中。
	# 探出来的量 = sim.gd 的 HEAD_FWD * 半径 ≈ 0.75 * 0.34 ≈ 0.25 格
	var head := SphereMesh.new()
	head.radius = 0.145 * s
	head.height = 0.29 * s
	head.radial_segments = 8
	head.rings = 5
	_add(root, head, Vector3(0, 1.45 * s, -0.30 * s), flesh)

	# 眼睛：只有一种红。追你的时候亮起来。
	var eye := SphereMesh.new()
	eye.radius = 0.042 * s
	eye.height = 0.084 * s
	eye.radial_segments = 5
	eye.rings = 3
	var em := _mat(Color(0.55, 0.05, 0.05), 0.4)
	em.emission_enabled = true
	em.emission = Color(0.9, 0.12, 0.08)
	em.emission_energy_multiplier = float(light_cfg["ambient"]) * 6.0 + 0.4
	var e1 := _add(root, eye, Vector3(-0.06 * s, 1.47 * s, -0.40 * s), em)
	var e2 := _add(root, eye, Vector3(0.06 * s, 1.47 * s, -0.40 * s), em)
	e1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	e2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.set_meta("eyes", [e1, e2])
	root.set_meta("eye_mat", em)

	var arm := BoxMesh.new()
	arm.size = Vector3(0.11 * s, 0.50 * s, 0.12 * s)
	var a1 := _add(root, arm, Vector3(-0.30 * s, 1.00 * s, -0.14 * s), dark)
	var a2 := _add(root, arm, Vector3(0.30 * s, 1.00 * s, -0.14 * s), dark)
	root.set_meta("arms", [a1, a2])

	var leg := BoxMesh.new()
	leg.size = Vector3(0.13 * s, 0.60 * s, 0.14 * s)
	var l1 := _add(root, leg, Vector3(-0.13 * s, 0.30 * s, 0), dark)
	var l2 := _add(root, leg, Vector3(0.13 * s, 0.30 * s, 0), dark)
	root.set_meta("legs", [l1, l2])

	root.set_meta("scale", s)
	return root


func _sync_zombie(z: Dictionary) -> void:
	var uid := int(z["uid"])
	var root: Node3D = zview.get(uid, null)
	if root == null:
		if zfree.is_empty():
			root = _make_zombie(str(z["id"]))
		else:
			root = zfree.pop_back()
		zview[uid] = root

	root.visible = true
	var s := float(z["scale"])
	var dead := bool(z["dead"])
	var sink := 0.0
	if dead:
		var dt := float(z["dead_t"])
		sink = -(2.2 - maxf(dt, 0.0)) * 1.1
	root.position = Vector3(float(z["x"]), sink, float(z["y"]))

	var fa := float(z["face"])
	root.rotation.y = atan2(-cos(fa), -sin(fa))

	var anim := float(z["anim"])
	var sw := sin(anim * 5.0) * (0.5 if not dead else 0.0)
	var legs: Array = root.get_meta("legs")
	(legs[0] as Node3D).position.z = sw * 0.22 * s
	(legs[1] as Node3D).position.z = -sw * 0.22 * s

	var arms: Array = root.get_meta("arms")
	var hunting := str(z["state"]) != "idle" and not dead
	var reach := -0.30 * s if hunting else -0.10 * s
	var bob := absf(sw) * 0.10 * s
	(arms[0] as Node3D).position.z = reach + bob
	(arms[1] as Node3D).position.z = reach + bob
	(arms[0] as Node3D).position.y = (0.98 + bob) * s
	(arms[1] as Node3D).position.y = (0.98 + bob) * s

	# 起手那一下：整个人往后仰 —— 玩家靠这个躲开
	var body := root.get_meta("body") as MeshInstance3D
	if str(z["state"]) == "wind" and not dead:
		var k := 1.0 - clampf(float(z["wt"]) / 0.44, 0.0, 1.0)
		body.rotation.x = lerp_angle(body.rotation.x, -0.42 * k, 0.35)
	elif not dead:
		body.rotation.x = lerp_angle(body.rotation.x, 0.10 if hunting else 0.0, 0.12)

	# 挨打的一瞬间发红
	var mat := root.get_meta("body_mat") as StandardMaterial3D
	var base := root.get_meta("body_col") as Color
	var ht := float(z["hit_t"]) / 0.16
	mat.albedo_color = base.lerp(Color(0.75, 0.10, 0.08), clampf(ht, 0.0, 1.0) * 0.85)

	var eyes: Array = root.get_meta("eyes")
	var em := root.get_meta("eye_mat") as StandardMaterial3D
	var glow := 0.25 + (2.6 if hunting else 0.0)
	em.emission_energy_multiplier = glow
	for e in eyes:
		(e as Node3D).visible = not dead or float(z["dead_t"]) < 1.4


func _free_zombie(uid: int) -> void:
	if zview.has(uid):
		var n: Node3D = zview[uid]
		n.visible = false
		zfree.append(n)
		zview.erase(uid)


func _make_pickup(kind: String) -> Node3D:
	var root := Node3D.new()
	world.add_child(root)
	var box := BoxMesh.new()
	box.size = Vector3(0.42, 0.32, 0.42)
	var col := Color(0.85, 0.85, 0.82) if kind == "med" else Color(0.28, 0.36, 0.24)
	var b := _add(root, box, Vector3(0, 0.18, 0), _mat(col, 0.8))
	b.name = "box"
	if kind == "med":
		var red := _mat(Color(0.75, 0.12, 0.12), 0.7)
		_add_box(root, Vector3(0.44, 0.10, 0.12), Vector3(0, 0.19, 0), red)
		_add_box(root, Vector3(0.12, 0.10, 0.44), Vector3(0, 0.19, 0), red)
	else:
		var band := BoxMesh.new()
		band.size = Vector3(0.46, 0.09, 0.14)
		_add(root, band, Vector3(0, 0.19, 0), _mat(Color(0.55, 0.45, 0.20), 0.7))
	root.set_meta("kind", kind)
	root.set_meta("key", kind)
	return root


## 掉在地上的武器：一块发光的底座 + 一圈转着的环，隔再远也认得出是件东西
func _make_weapon_pickup(wep_id: String) -> Node3D:
	var root := Node3D.new()
	world.add_child(root)

	var pedestal := CylinderMesh.new()
	pedestal.top_radius = 0.44
	pedestal.bottom_radius = 0.50
	pedestal.height = 0.12
	pedestal.radial_segments = 10
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.20, 0.20, 0.24)
	pm.emission_enabled = true
	pm.emission = Color(0.95, 0.72, 0.25)
	pm.emission_energy_multiplier = 1.6
	_add(root, pedestal, Vector3(0, 0.06, 0), pm)

	var halo := TorusMesh.new()
	halo.inner_radius = 0.60
	halo.outer_radius = 0.68
	var hm := StandardMaterial3D.new()
	hm.albedo_color = Color(1.0, 0.80, 0.32, 0.9)
	hm.emission_enabled = true
	hm.emission = Color(1.0, 0.75, 0.25)
	hm.emission_energy_multiplier = 2.4
	hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var hi := _add(root, halo, Vector3(0, 0.02, 0), hm)
	hi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# 武器本体立在那儿，跟手上拿的是同一个模型
	# 注意：prop 必须是 root 的子节点。挂到 wep_pivot 下面的话，
	# 地上那把会跟着主角的手一起转。
	var prop := Node3D.new()
	prop.position = Vector3(0, 0.42, 0)
	root.add_child(prop)
	var src: Node3D = wep_nodes.get(wep_id, null)
	if src != null:
		for c in src.get_children():
			prop.add_child(c.duplicate())

	root.set_meta("kind", "wep")
	root.set_meta("key", wep_id)
	return root


func _sync_pickup(pk: Dictionary, idx: int) -> void:
	var kind := str(pk["kind"])
	var key := str(pk.get("wep", kind))
	var root: Node3D = pickview.get(idx, null)
	if root == null:
		if pickfree.is_empty():
			root = _make_any_pickup(kind, key)
		else:
			var cand: Node3D = pickfree.pop_back()
			if str(cand.get_meta("key", "")) == key:
				root = cand
			else:
				cand.queue_free()
				root = _make_any_pickup(kind, key)
		pickview[idx] = root
	root.visible = true
	var bob := sin(float(pk["t"]) * 2.6) * 0.07
	root.position = Vector3(float(pk["x"]), bob, float(pk["y"]))
	root.rotation.y = float(pk["t"]) * (1.7 if kind == "wep" else 0.9)


func _make_any_pickup(kind: String, key: String) -> Node3D:
	if kind == "wep":
		return _make_weapon_pickup(key)
	return _make_pickup(kind)


func _free_pickup(idx: int) -> void:
	if pickview.has(idx):
		var n: Node3D = pickview[idx]
		n.visible = false
		pickfree.append(n)
		pickview.erase(idx)


# ══════════════════════════════════════════════════════════
#  相机（斜俯视架，沿用青石镇那套 pitch/dist/zoom）
# ══════════════════════════════════════════════════════════

func _make_camera() -> void:
	cam = Camera3D.new()
	cam.fov = float(cam_cfg["fov"])
	cam.near = 0.05
	cam.far = 260.0
	add_child(cam)
	cam_pitch = float(cam_cfg["pitch"])
	if _dev_zoom > 0.0:
		cam_zoom = clampf(_dev_zoom, float(cam_cfg["zoom_min"]), float(cam_cfg["zoom_max"]))
	cam_pivot = Vector3(sim.player_pos().x, 0.0, sim.player_pos().y)
	_apply_camera()
	cam.make_current()


func _apply_camera() -> void:
	var dist := float(cam_cfg["dist"]) * cam_zoom
	var off := Vector3(0.0, sin(cam_pitch), cos(cam_pitch)) * dist
	off = off.rotated(Vector3.UP, cam_yaw)
	cam.position = cam_pivot + off + cam_shake
	cam.look_at(cam_pivot + Vector3(0.0, 0.6, 0.0) + cam_shake, Vector3.UP)


func _tick_camera(delta: float) -> void:
	var p := sim.player_pos()
	if Input.is_key_pressed(KEY_Q):
		cam_yaw -= delta * float(cam_cfg["yaw_key"])
	if Input.is_key_pressed(KEY_E):
		cam_yaw += delta * float(cam_cfg["yaw_key"])

	# 视点往准星方向偏一点：开枪前就能看见前面有什么
	var lead := Vector2(cos(float(sim.player["aim_a"])), sin(float(sim.player["aim_a"]))) * float(cam_cfg["lead"])
	var want := Vector3(p.x + lead.x, 0.0, p.y + lead.y)
	if _dev_cam.x > -900.0:
		want = Vector3(_dev_cam.x, 0.0, _dev_cam.y)
	cam_pivot = cam_pivot.lerp(want, minf(1.0, delta * float(cam_cfg["follow"])))
	cam_pivot.x = clampf(cam_pivot.x, 0.0, float(sim.map_w))
	cam_pivot.z = clampf(cam_pivot.z, 0.0, float(sim.map_h))

	var sh := sim.shake
	cam_shake = Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * sh * 0.30
	_apply_camera()


# ══════════════════════════════════════════════════════════
#  每帧
# ══════════════════════════════════════════════════════════

func _process(delta: float) -> void:
	var d := clampf(delta, 0.0, MAX_STEP)

	if running and not paused:
		_read_input()
		sim.step(d)
		_drain_events()
		_tick_audio()
	elif death_t >= 0.0:
		# 死了也让镜头继续跟着，免得画面僵住
		sim.tracers.clear()
		_tick_fx_views(0.0)

	_sync_scene()
	_tick_camera(d)
	_apply_sky()
	_refresh_hud()
	_dev_autoplace_tick()
	_dev_hooks(d)


## 当前选中的东西能不能干在这一格。
## 工事：位置要对（室内 / 室外），门闩还得正好是门框。
## 采集：目标得对（树 / 废料堆 / 没翻过的屋子）。
func _can_build_here(gx: int, gy: int) -> bool:
	var flat := _tab_flat(build_tab)
	if build_pick < 0 or build_pick >= flat.size():
		return false
	var bid := flat[build_pick]
	if build_tab == 2:
		return sim.can_gather_at(gx, gy, bid)
	var bd: Dictionary = bdef.get(bid, {})
	var want_in := String(bd.get("place", "out")) == "in"
	if not sim.can_place_in(gx, gy, want_in):
		return false
	if (bid == "doorbar" or bid == "irongate") and not sim.is_door(gx, gy):
		return false
	return true


## 调试用：模拟「鼠标指着这一格然后点一下」的那条链。
## 鼠标 → 地面 → 选中格 → build_at，整条路都在这儿跑一遍。
func _dev_autoplace_tick() -> void:
	if not _dev_autoplace or not build_mode or death_t >= 0.0:
		return
	_update_hover()
	if hover_cell.x >= 0 and _can_build_here(hover_cell.x, hover_cell.y):
		_do_build(hover_cell.x, hover_cell.y)


func _read_input() -> void:
	var v := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		v.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		v.x += 1.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		v.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		v.y += 1.0
	sim.move_in = v

	if _demo:
		_auto_play()
	else:
		sim.aim = _screen_to_ground(get_viewport().get_mouse_position())
		# 建造模式下左键是「放东西」，不是开枪
		sim.want_fire = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not build_mode
		sim.want_dash = Input.is_key_pressed(KEY_SHIFT)
		_update_hover()

	if _dev_away > 0:
		_pin_away()
	if _dev_tp.x >= 0.0:
		_teleport()

	var r := Input.is_key_pressed(KEY_R)
	sim.want_reload = r and not reload_latch
	reload_latch = r


## 调试：把玩家瞬移到指定格。用来拍屋里、拍房间名这类必须站在特定位置的画面。
func _teleport() -> void:
	sim.player["x"] = _dev_tp.x + 0.5
	sim.player["y"] = _dev_tp.y + 0.5
	sim.move_in = Vector2.ZERO


## 调试：把玩家钉在离工地 N 格远的地方。
## 用来验证「人不在旁边就停工」这条 —— 渲染层的黄区该转红。
func _pin_away() -> void:
	if sim.sites.is_empty():
		return
	var s: Dictionary = sim.sites[0]
	var c := Vector2(float(s["x"]) + 0.5, float(s["y"]) + 0.5)
	# 绕着工地找一圈，挑一个能走到的方向
	for k in range(12):
		var a := float(k) * TAU / 12.0
		var p := c + Vector2(cos(a), sin(a)) * float(_dev_away)
		if not sim._walkable(int(floor(p.x)), int(floor(p.y))):
			continue
		sim.player["x"] = p.x
		sim.player["y"] = p.y
		sim.move_in = Vector2.ZERO
		return


## 从 a 到 b 能不能直着走过去（沿途每一格都得能走）。
##
## 机器人没有寻路，只会直着走 —— 隔着一堵土墙它就永远过不去。
## 以前营地是空地，碰不上这问题；现在屋里屋外分开了，营地圈里
## 隔着一栋土房，这儿就成死结了。所以选建造位之前先探一次路。
func _straight_reachable(a: Vector2, b: Vector2i) -> bool:
	var dst := Vector2(b.x + 0.5, b.y + 0.5)
	var dist := a.distance_to(dst)
	if dist < 0.6:
		return true
	var steps := int(ceil(dist * 2.0))
	for k in range(steps + 1):
		var t := float(k) / float(steps)
		var p := a.lerp(dst, t)
		var gx := int(floor(p.x))
		var gy := int(floor(p.y))
		if gx < 0 or gy < 0 or gx >= sim.map_w or gy >= sim.map_h:
			return false
		if not sim._walkable(gx, gy):
			return false
	return true


## 鼠标指着哪一格。建不建得了由 sim 判。
func _update_hover() -> void:
	hover_cell = Vector2i(-1, -1)
	if cam == null:
		return
	var mp := _dev_mouse if _dev_mouse.x >= 0.0 else get_viewport().get_mouse_position()
	var g := _screen_to_ground(mp)
	var gx := int(floor(g.x))
	var gy := int(floor(g.y))
	if gx < 0 or gy < 0 or gx >= sim.map_w or gy >= sim.map_h:
		return
	if _can_build_here(gx, gy):
		hover_cell = Vector2i(gx, gy)
		return
	# 已经建了东西的格子也高亮 —— 要能指着它拆
	for b in sim.buildings:
		var bd: Dictionary = b
		if int(bd["x"]) == gx and int(bd["y"]) == gy:
			hover_cell = Vector2i(gx, gy)
			return


## 自检 / 截图用的托管操作：会走位、会追着打、拿刀会贴上去
func _auto_play() -> void:
	var me := sim.player_pos()
	# 白天不打仗，去捡料、去看地上掉的武器
	if sim.day_phase == "day" or sim.day_phase == "dusk":
		if _auto_scavenge(me):
			return
	var near := Vector2.INF
	var best := 9999.0
	for z in sim.zombies:
		if z["dead"]:
			continue
		var d := Vector2(z["x"], z["y"]).distance_to(me)
		if d < best:
			best = d
			near = Vector2(z["x"], z["y"])
	if near == Vector2.INF:
		sim.aim = me + Vector2(6.0, 0.0)
		sim.want_fire = false
		sim.move_in = Vector2.ZERO
		sim.want_dash = false
		sim.want_reload = false
		return

	sim.aim = near
	var wd: Dictionary = wdef.get(str(sim.player["wep"]), {})
	var to := (near - me).normalized()

	# 拿着长刀就退着砍：够得着就别再往里钻，贴太近反而被围死
	var melee := str(wd.get("kind", "")) == "melee"
	if melee:
		var reach := float(wd.get("range", 2.9))
		if best > reach * 0.62:
			sim.move_in = to
		elif best < reach * 0.34:
			sim.move_in = -to
		else:
			sim.move_in = to.orthogonal() * (1.0 if int(sim.t * 0.7) % 2 == 0 else -1.0)
		sim.want_fire = best < reach * 0.95
	elif best < 5.0:
		sim.move_in = -to + to.orthogonal() * sin(sim.t * 0.8) * 0.6
		sim.want_fire = best < 14.0
	else:
		sim.move_in = Vector2.ZERO
		sim.want_fire = best < 26.0
	sim.want_dash = false
	sim.want_reload = str(wd.get("kind", "")) == "ranged" and int(sim.player["mag"]) <= 0


## 白天：先捡地上的武器，再捡料，然后拿料换工事。
## 返回 true 表示这一帧不打仗。
func _auto_scavenge(me: Vector2) -> bool:
	# 地上的武器优先 —— 天亮扔下的那把，错过就得再等一天
	var wt := Vector2.INF
	var wbest := 9999.0
	for pk in sim.pickups:
		if str(pk["kind"]) != "wep":
			continue
		var p := Vector2(pk["x"], pk["y"])
		var d2 := p.distance_to(me)
		if d2 < wbest:
			wbest = d2
			wt = p
	if wt != Vector2.INF:
		_auto_walk_to(wt)
		return true

	# 手上有个工地：守着它。这是白天唯一不能走开的事。
	if not sim.sites.is_empty():
		var s: Dictionary = sim.sites[0]
		var sp := Vector2(float(s["x"]) + 0.5, float(s["y"]) + 0.5)
		var keep := float(tune["build"].get("build_radius", 3.2)) * 0.6
		if sp.distance_to(me) > keep:
			_auto_walk_to(sp)
		else:
			sim.move_in = Vector2.ZERO
			sim.aim = sp
			sim.want_fire = false
			sim.want_reload = false
			sim.want_dash = false
		return true

	# 有料就先把料换成工事
	var wood := int(sim.res_stocks.get("wood", 0))
	var scrap := int(sim.res_stocks.get("scrap", 0))
	var want := ""
	# 顺序按造价从高到低挑。
	# （原来「wood >= 2」写在 trap / brazier 前面，后两个分支永远走不到 —— 是个真 bug）
	if _dev_indoor:
		# 调试模式：只造室内的，好拍屋里长什么样
		if wood >= 3:
			want = "shelf"
		elif wood >= 2 and scrap >= 1:
			want = "doorbar"
	elif wood >= 3 and scrap >= 2:
		want = "barricade"
	elif wood >= 2 and scrap >= 3:
		want = "trap"
	elif wood >= 2 and scrap >= 2:
		want = "brazier"
	elif wood >= 2:
		want = "spike"
	if want != "":
		var want_in := _dev_indoor
		# 围成一圈：挨着已有工事的不选，不然全堆成一坨
		# 建造范围取消了（build.radius = 999），所以不能拿它当搜索窗口 ——
		# 那等于每帧扫整张地图（4800 格 × 建筑数），帧率直接掉到个位数。
		# 改成以玩家为中心的一小片。
		var rad := 6.0
		var g0x := int(floor(me.x - rad)) - 1
		var g0y := int(floor(me.y - rad)) - 1
		var g1x := int(ceil(me.x + rad)) + 1
		var g1y := int(ceil(me.y + rad)) + 1
		var best_cell := Vector2i(-1, -1)
		var best_d := 1e20
		for gx in range(maxi(1, g0x), mini(sim.map_w - 1, g1x)):
			for gy in range(maxi(1, g0y), mini(sim.map_h - 1, g1y)):
				if not sim.can_place_in(gx, gy, want_in):
					continue
				# 门闩只能闩门框
				if want == "doorbar" and not sim.is_door(gx, gy):
					continue
				# 得走得到。隔着土房的地方不作数 —— 机器人不会绕路。
				if not _straight_reachable(me, Vector2i(gx, gy)):
					continue
				# 别选太远的：建完之后那格自己就挡路了，走过去会撞上，
				# 「守着工地」就变成「永远撞在工地上」—— 机器人会死锁。
				if Vector2(gx + 0.5, gy + 0.5).distance_to(me) > 4.0:
					continue
				var d := Vector2(gx + 0.5, gy + 0.5).distance_to(me)
				if d < 1.2 or d > rad - 0.2:
					continue
				var touch := false
				for b in sim.buildings:
					var bd: Dictionary = b
					if absi(int(bd["x"]) - gx) + absi(int(bd["y"]) - gy) <= 1:
						touch = true
						break
				if touch:
					continue
				if d < best_d:
					best_d = d
					best_cell = Vector2i(gx, gy)
		if best_cell.x >= 0:
			sim.build_at(best_cell.x, best_cell.y, want)

	# 再去捡料。先捡最缺的那种，不然会出现「一堆废铁，没木头」
	# 只挑直着走得到的 —— 机器人不会绕路，隔着一堵土墙它就站那儿发一晚上呆。
	var need_wood := int(sim.res_stocks.get("wood", 0)) < int(sim.res_stocks.get("scrap", 0))
	var best := 9999.0
	var tgt := Vector2.ZERO
	for n in sim.res_nodes:
		var nd: Dictionary = n
		if need_wood and String(nd["kind"]) != "wood":
			continue
		if not _straight_reachable(me, Vector2i(int(floor(float(nd["x"]))), int(floor(float(nd["y"]))))):
			continue
		var d := Vector2(nd["x"], nd["y"]).distance_to(me)
		if d < best:
			best = d
			tgt = Vector2(nd["x"], nd["y"])
	if tgt == Vector2.ZERO:
		for n2 in sim.res_nodes:
			var nd2: Dictionary = n2
			var d2 := Vector2(nd2["x"], nd2["y"]).distance_to(me)
			if d2 < best:
				best = d2
				tgt = Vector2(nd2["x"], nd2["y"])
	if tgt != Vector2.ZERO:
		_auto_walk_to(tgt)
	else:
		sim.move_in = Vector2.ZERO
		sim.aim = me + Vector2(5.0, 0.0)
	sim.want_fire = false
	sim.want_reload = false
	sim.want_dash = false
	return true


## 朝一个点走。撞墙就自己拐一下。
func _auto_walk_to(tgt: Vector2) -> void:
	var me := sim.player_pos()
	var to := (tgt - me)
	if to.length() < 0.2:
		sim.move_in = Vector2.ZERO
		sim.aim = tgt
		return
	# 走导航图。直线撞墙就永远过不去 —— 屋里屋外一分开，
	# 营地圈里隔着一栋土房，机器人会站在墙根一晚上不动。
	var nd := sim.nav_dir(me, tgt, get_process_delta_time())
	if nd.length() > 0.01:
		sim.move_in = nd.normalized()
	else:
		sim.move_in = to.normalized()
	sim.aim = tgt
	sim.want_fire = false
	sim.want_reload = false
	sim.want_dash = false
	# 顶着墙就横着挪
	var moved := me.distance_to(_auto_last)
	_auto_last = me
	if moved < 0.012:
		_auto_stuck += get_process_delta_time()
	else:
		_auto_stuck = 0.0
	if _auto_stuck > 0.4:
		sim.move_in = to.orthogonal()
		_auto_stuck = 0.0


func _screen_to_ground(sp: Vector2) -> Vector2:
	var from := cam.project_ray_origin(sp)
	var dir := cam.project_ray_normal(sp)
	if absf(dir.y) < 0.0001:
		return sim.player_pos()
	var t := -from.y / dir.y
	if t < 0.0:
		return sim.player_pos()
	var p := from + dir * t
	return Vector2(p.x, p.z)


func _drain_events() -> void:
	for e in sim.drain_events():
		_play_sound(str(e["k"]))
		match str(e["k"]):
			"shot":
				if muzzle_light:
					muzzle_light.light_energy = 6.0
				cam_shake = Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * 0.06
			"hit", "head":
				_hit_flash = 0.18
				_hit_mark = 0.22
			"kill":
				_hit_mark = 0.30
			"hurt":
				_hit_flash = 0.45
				# 建造模式里左键是放东西，打不了。
				# 挨一下就自动退出，省得被围着打还点着鼠标。
				if build_mode:
					build_mode = false
					_push_log("[color=#d06a5a]被咬了！先打架。[/color]")
			"wave":
				_push_log("[color=#e8c37a]第 %d 波[/color]" % int(e["n"]))
			"dawn":
				_push_log("[color=#9fd18a]天亮了 · 第 %d 天[/color]" % int(e["n"]))
			"dusk":
				_push_log("[color=#e0a05a]天黑了。没捡的料全没了。[/color]")
			"night":
				_push_log("[color=#d06a5a]第 %d 夜 · 它们来了[/color]" % int(e["n"]))
			"burn":
				var bn := int(e["n"])
				if bn > 0:
					_push_log("[color=#f0d08a]晨光烧掉 %d 只。[/color]" % bn)
			"res":
				var rk := str(e["kind"])
				_push_log("[color=#9fd18a]捡到 %s ×%d[/color]"
					% ["木料" if rk == "wood" else "废铁", int(e["n"])])
			"site":
				var sbd: Dictionary = bdef.get(str(e["id"]), {})
				_play_sound("build")
				_push_log("[color=#8fd0b8]开工：%s。守着它才推进。[/color]" % str(sbd.get("name", "")))
			"busy":
				_push_log("[color=#d09a6a]手上还有一个工地没干完。[/color]")
			"build":
				var bd3: Dictionary = bdef.get(str(e["id"]), {})
				_play_sound("build")
				_push_log("[color=#8fd0b8]%s 造好了。[/color]" % str(bd3.get("name", "")))
			"gather":
				# 采集完成：出货 + 地形变了
				var gid := str(e["id"])
				var rk := str(e.get("res", "wood"))
				var gn := int(e.get("n", 0))
				_play_sound("res")
				_push_log("[color=#8fd0b8]采到 %d 份%s[/color]"
					% [gn, str(RES_NAME.get(rk, rk))])
				if gid == "chop":
					_rebuild_obs(sim.OK_TREE)
				elif gid == "salvage":
					_rebuild_obs(sim.OK_SCRAP)
			"unbuild":
				_push_log("[color=#8a8578]拆掉了，料退了一半。[/color]")
			"bhit":
				_play_sound("bhit")
			"bbreak":
				_push_log("[color=#d06a5a]工事被撞塌了。[/color]")
			"nores":
				_push_log("[color=#d09a6a]料不够。[/color]")
			"offer":
				var wd: Dictionary = wdef.get(str(e["id"]), {})
				_push_log("[color=#f0c860]地上有把 %s，去看看。[/color]" % str(wd.get("name", "")))
			"wep":
				var wd2: Dictionary = wdef.get(str(e["id"]), {})
				_push_log("[color=#9fd18a]%s[/color]\n[color=#7f8a96]%s[/color]"
					% [str(wd2.get("line", "")), str(wd2.get("name", ""))])
			"pickup":
				if str(e["kind"]) == "wep":
					pass
				elif str(e["kind"]) == "junk":
					_push_log("[color=#8a8578]一箱子弹。手上拿的是刀，白捡的。[/color]")
			"clear":
				_push_log("[color=#9fd18a]清场。喘口气，补给已经落地。[/color]")
			"over":
				_on_death()
	_hit_flash = maxf(0.0, _hit_flash - get_process_delta_time())
	_hit_mark = maxf(0.0, _hit_mark - get_process_delta_time())
	if muzzle_light:
		muzzle_light.light_energy = maxf(0.0, muzzle_light.light_energy - get_process_delta_time() * 46.0)


# ══════════════════════════════════════════════════════════
#  画面同步
# ══════════════════════════════════════════════════════════

func _sync_scene() -> void:
	# —— 主角 ——
	var p := sim.player
	var pp := sim.player_pos()
	hero.position = Vector3(pp.x, 0.0, pp.y)
	var aim_dir := Vector2(cos(float(p["aim_a"])), sin(float(p["aim_a"])))
	hero_pivot.rotation.y = atan2(-aim_dir.x, -aim_dir.y)

	var moving := bool(p["moving"])
	var w := float(p["walk"])
	hero_legL.position.z = (sin(w) * 0.26 if moving else 0.0)
	hero_legR.position.z = (-sin(w) * 0.26 if moving else 0.0)
	hero_body.position.y = 0.82 + (absf(sin(w)) * 0.045 if moving else 0.0)
	hero_armL.position.z = -0.16
	hero_armR.position.z = -0.22

	# —— 手上那把：只切可见性，节点全都建好了 ——
	var wid := str(p["wep"])
	for id in wep_nodes.keys():
		(wep_nodes[id] as Node3D).visible = id == wid

	# 近战挥砍：0 → 挥出 → 收回来
	var sw := float(p["swing"])
	if sw > 0.0:
		var k := 1.0 - sw / 0.26
		var e := sin(k * PI)
		wep_pivot.rotation.y = -1.45 * e
		wep_pivot.rotation.x = -0.55 * e
		hero_armR.rotation.x = -0.9 * e
		hero_armL.rotation.x = -0.9 * e
	elif float(p["reload_t"]) > 0.0:
		# 换弹的时候手往下压一点
		var k2 := sin(float(p["reload_t"]) / 1.25 * PI) * 0.35
		wep_pivot.position.y = 1.06 - k2
		wep_pivot.rotation.x = k2 * 0.8
		hero_armR.rotation.x = 0.0
		hero_armL.rotation.x = 0.0
	else:
		wep_pivot.position.y = 1.06
		wep_pivot.rotation.x = 0.0
		hero_armR.rotation.x = 0.0
		hero_armL.rotation.x = 0.0

	# 挨打时整个人一歪
	var ht := float(p["hurt_t"]) / 0.38
	hero_body.rotation.z = sin(float(p["hurt_t"]) * 42.0) * 0.22 * ht

	# —— 丧尸 ——
	var seen: Dictionary = {}
	for z in sim.zombies:
		seen[int(z["uid"])] = true
		_sync_zombie(z)
	for uid in zview.keys():
		if not seen.has(uid):
			_free_zombie(int(uid))

	# —— 补给 ——
	var pseen: Dictionary = {}
	for i in range(sim.pickups.size()):
		_sync_pickup(sim.pickups[i], i)
		pseen[i] = true
	for i in pickview.keys():
		if not pseen.has(i):
			_free_pickup(int(i))

	_sync_build_scene()

	_tick_fx_views(get_process_delta_time())


## 建造物 / 料堆 的画面同步
func _sync_build_scene() -> void:
	# 建造模式：亮出鼠标指着的那格（院子地界一直亮着，那是「我的家」）
	if hover_marker:
		hover_marker.visible = build_mode and hover_cell.x >= 0
		if hover_marker.visible:
			hover_marker.position = Vector3(float(hover_cell.x) + 0.5, 0.0, float(hover_cell.y) + 0.5)
			# 绿框 = 能建；橙框 = 这儿已经有东西，按右键拆
			if hover_marker.has_meta("mat"):
				var fm2 := hover_marker.get_meta("mat") as StandardMaterial3D
				if fm2 != null:
					if _can_build_here(hover_cell.x, hover_cell.y):
						fm2.albedo_color = Color(0.85, 1.0, 0.88, 0.95)
						fm2.emission = Color(0.45, 0.95, 0.75)
					else:
						fm2.albedo_color = Color(1.0, 0.78, 0.52, 0.95)
						fm2.emission = Color(0.95, 0.60, 0.25)

	# 工地：同时只有一个
	while siteview.size() < sim.sites.size():
		siteview.append(_make_site())
	while siteview.size() > sim.sites.size():
		siteview.pop_back().queue_free()
	for i in range(siteview.size()):
		var s: Dictionary = sim.sites[i]
		var sn: Node3D = siteview[i]
		sn.position = Vector3(float(s["x"]) + 0.5, 0.0, float(s["y"]) + 0.5)
		sn.rotation.y = float(s.get("rot", 0.0))
		# 进度条在 HUD 上画（俯视角下 3D 小方块会被透视压扁，看不见）
		# 人不在旁边时地面黄区变红 —— 提醒你「停工了」
		var prog := clampf(float(s["t"]) / maxf(0.1, float(s["build_time"])), 0.0, 1.0)
		var near := bool(s.get("near", false))
		_site_warn(sn, near, prog)

	# 建造物：数量对不上就重建。丧尸会啃掉它们，所以真的会变。
	while bldview.size() < sim.buildings.size():
		var b: Dictionary = sim.buildings[bldview.size()]
		bldview.append(_make_building(String(b["id"])))
	while bldview.size() > sim.buildings.size():
		bldview.pop_back().queue_free()
	for i in range(bldview.size()):
		var b2: Dictionary = sim.buildings[i]
		var node2: Node3D = bldview[i]
		node2.position = Vector3(float(b2["x"]) + 0.5, 0.0, float(b2["y"]) + 0.5)
		node2.rotation.y = float(b2.get("rot", 0.0))
		# 火在烧
		var fl := sin(float(b2["t"]) * 7.0) * 0.5 + 0.5
		# 注意：Godot 4 的 get_meta(name, default) 缺 key 时照样往 stderr 刷错误
		# （每帧两行能刷出四万行日志），set_meta(name, null) 又等于删键。
		# 所以只能先 has_meta 判一下。
		if node2.has_meta("flame"):
			(node2.get_meta("flame") as Node3D).scale = Vector3.ONE * (0.85 + fl * 0.3)
		if node2.has_meta("light"):
			(node2.get_meta("light") as OmniLight3D).light_energy = \
				float(bdef[String(b2["id"])].get("light", 8.0)) * (0.82 + fl * 0.25)

	# 料堆：白天才有。黄昏一到就全没了
	while resview.size() < sim.res_nodes.size():
		var n3: Dictionary = sim.res_nodes[resview.size()]
		resview.append(_make_resource(String(n3["kind"])))
	while resview.size() > sim.res_nodes.size():
		resview.pop_back().queue_free()
	for i in range(resview.size()):
		var n4: Dictionary = sim.res_nodes[i]
		var node3: Node3D = resview[i]
		node3.position = Vector3(float(n4["x"]), 0.0, float(n4["y"]))
		node3.rotation.y = float(n4["t"]) * 0.35


func _tick_fx_views(delta: float) -> void:
	# 血点
	var n := 0
	for q in sim.particles:
		if n >= partview.size():
			break
		var node: MeshInstance3D = partview[n]
		node.visible = true
		node.position = Vector3(float(q["x"]), float(q["z"]), float(q["y"]))
		node.scale = Vector3.ONE * float(q["r"]) * 2.0
		(node.material_override as StandardMaterial3D).albedo_color = q["col"]
		n += 1
	for i in range(n, partview.size()):
		partview[i].visible = false

	# 地面血迹
	var m := 0
	for q in sim.decals:
		if m >= decalview.size():
			break
		var node: MeshInstance3D = decalview[m]
		node.visible = true
		node.position = Vector3(float(q["x"]), 0.012, float(q["y"]))
		node.scale = Vector3.ONE * float(q["r"]) * 2.0
		m += 1
	for i in range(m, decalview.size()):
		decalview[i].visible = false

	# 曳光
	var k := 0
	for q in sim.tracers:
		if k >= traceview.size():
			break
		var a: Vector2 = q["a"]
		var b: Vector2 = q["b"]
		var d := b - a
		var l := maxf(d.length(), 0.02)
		var node: MeshInstance3D = traceview[k]
		node.visible = true
		node.position = Vector3((a.x + b.x) * 0.5, 1.02, (a.y + b.y) * 0.5)
		node.scale = Vector3(1.0, 1.0, l)
		node.look_at(Vector3(b.x, 1.02, b.y), Vector3.UP)
		k += 1
	for i in range(k, traceview.size()):
		traceview[i].visible = false


# ══════════════════════════════════════════════════════════
#  HUD
# ══════════════════════════════════════════════════════════

func _make_hud() -> void:
	if hud != null:
		hud.queue_free()
	hud = CanvasLayer.new()
	add_child(hud)

	# 血条 / 体力条
	var back := ColorRect.new()
	back.color = Color(0.05, 0.05, 0.07, 0.55)
	back.position = Vector2(22, 22)
	back.size = Vector2(232, 46)
	hud.add_child(back)

	hp_bar = ColorRect.new()
	hp_bar.color = Color(0.66, 0.14, 0.13, 0.92)
	hp_bar.position = Vector2(26, 26)
	hp_bar.size = Vector2(224, 18)
	hud.add_child(hp_bar)

	st_bar = ColorRect.new()
	st_bar.color = Color(0.55, 0.45, 0.18, 0.85)
	st_bar.position = Vector2(26, 48)
	st_bar.size = Vector2(224, 8)
	hud.add_child(st_bar)

	hp_txt = _label("", 12, Color(0.92, 0.90, 0.86, 0.85))
	hp_txt.position = Vector2(26, 24)
	hud.add_child(hp_txt)

	# 波次 → 昼夜
	wave_txt = _label("", 26, Color(0.93, 0.90, 0.84))
	wave_txt.position = Vector2(500, 22)
	wave_txt.size = Vector2(280, 34)
	hud.add_child(wave_txt)

	sub_txt = _label("", 14, Color(0.62, 0.66, 0.72))
	sub_txt.position = Vector2(500, 58)
	sub_txt.size = Vector2(320, 22)
	hud.add_child(sub_txt)

	# 施工进度
	site_txt = _label("", 15, Color(0.96, 0.82, 0.42))
	site_txt.position = Vector2(500, 84)
	site_txt.size = Vector2(320, 24)
	hud.add_child(site_txt)

	# 施工进度条：8 个小方块，一格一格亮起来
	site_slots.clear()
	for i in range(8):
		var r := ColorRect.new()
		r.color = Color(0.20, 0.18, 0.16, 0.85)
		r.position = Vector2(500 + float(i) * 18, 108)
		r.size = Vector2(15, 10)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hud.add_child(r)
		site_slots.append(r)

	# 料：木料 / 废铁
	res_txt = _label("", 15, Color(0.80, 0.72, 0.52))
	res_txt.position = Vector2(266, 30)
	res_txt.size = Vector2(240, 22)
	hud.add_child(res_txt)

	# 击杀
	kill_txt = _label("", 15, Color(0.72, 0.74, 0.78))
	kill_txt.position = Vector2(1010, 26)
	kill_txt.size = Vector2(250, 24)
	hud.add_child(kill_txt)

	# 弹药
	ammo_txt = _label("", 30, Color(0.95, 0.93, 0.88))
	ammo_txt.position = Vector2(940, 636)
	ammo_txt.size = Vector2(320, 44)
	ammo_txt.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hud.add_child(ammo_txt)

	# 手上的家伙
	wep_txt = _label("", 15, Color(0.78, 0.72, 0.52))
	wep_txt.position = Vector2(880, 608)
	wep_txt.size = Vector2(380, 24)
	wep_txt.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hud.add_child(wep_txt)

	# 提示
	hint = _label("WASD 走 · 鼠标瞄 · 左键打 · R 换弹 · 1-4 换武器 · Shift 冲 · 滚轮缩放 · Q/E 转视角 · B 建造 · P 暂停 · M 静音 · F2 补料", 12, Color(0.55, 0.58, 0.63))
	hint.position = Vector2(22, 684)
	hint.size = Vector2(1180, 20)
	hud.add_child(hint)

	# 事件流水
	feed = RichTextLabel.new()
	feed.bbcode_enabled = true
	feed.scroll_active = false
	feed.position = Vector2(22, 560)
	feed.size = Vector2(560, 110)
	feed.add_theme_font_size_override("normal_font_size", 14)
	if font:
		feed.add_theme_font_override("normal_font", font)
		feed.add_theme_font_override("bold_font", font)
	hud.add_child(feed)

	# 准星
	cross = Control.new()
	cross.set_anchors_preset(Control.PRESET_FULL_RECT)
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cross.draw.connect(_draw_cross)
	hud.add_child(cross)

	_make_over_panel()
	_make_build_panel()


## 建造面板。按 B 打开。
##
## 卡片式。两个维度是**交叉**的，不是一套东西：
##   · 位置：室内 / 室外  —— 决定「能建在哪儿」
##   · 功能：生存 / 防御 / 攻击 —— 决定「这是什么东西」
## 所以面板是「室内 / 室外」两个页签，每页里按三类分区。
func _make_build_panel() -> void:
	build_panel = Control.new()
	build_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	build_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	build_panel.visible = false
	hud.add_child(build_panel)

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.06, 0.90)
	bg.position = Vector2(742, 80)
	bg.size = Vector2(518, 400)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	build_panel.add_child(bg)

	var edge := ColorRect.new()
	edge.color = Color(0.35, 0.75, 0.65, 0.75)
	edge.position = Vector2(742, 80)
	edge.size = Vector2(518, 2)
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	build_panel.add_child(edge)

	var vbox := VBoxContainer.new()
	vbox.position = Vector2(758, 92)
	vbox.custom_minimum_size = Vector2(486, 380)
	vbox.size = Vector2(486, 380)
	vbox.add_theme_constant_override("separation", 6)
	build_panel.add_child(vbox)

	# 标题 + 手上的料
	var head := HBoxContainer.new()
	head.custom_minimum_size = Vector2(486, 22)
	vbox.add_child(head)
	var ttl := _label("[ 营地工事 ]", 16, Color(0.90, 0.92, 0.90))
	ttl.custom_minimum_size = Vector2(150, 22)
	head.add_child(ttl)
	build_stock_lbl = _label("", 14, Color(0.84, 0.78, 0.56))
	build_stock_lbl.custom_minimum_size = Vector2(320, 22)
	build_stock_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(build_stock_lbl)

	# 页签：室外 / 室内 / 采集
	var tabs := HBoxContainer.new()
	tabs.custom_minimum_size = Vector2(486, 30)
	tabs.add_theme_constant_override("separation", 8)
	vbox.add_child(tabs)
	for i in range(TAB_COUNT):
		var tb := Button.new()
		tb.text = TAB_NAMES[i]
		tb.custom_minimum_size = Vector2(100, 30)
		tb.focus_mode = Control.FOCUS_NONE
		tb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tb.pressed.connect(_on_tab_pressed.bind(i))
		tabs.add_child(tb)
		build_tab_btns.append(tb)
	var tip := _label("← → 换页签", 12, Color(0.52, 0.55, 0.60))
	tip.custom_minimum_size = Vector2(240, 30)
	tip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tabs.add_child(tip)

	# 三个页签的内容
	build_cards.clear()
	build_boxes.clear()
	for tab in range(TAB_COUNT):
		var box := VBoxContainer.new()
		box.custom_minimum_size = Vector2(486, 300)
		box.size = Vector2(486, 300)
		box.add_theme_constant_override("separation", 4)
		vbox.add_child(box)
		build_boxes.append(box)
		_fill_tab_box(box, tab)

	# 底部提示
	build_foot_lbl = _label("", 13, Color(0.72, 0.76, 0.80))
	build_foot_lbl.custom_minimum_size = Vector2(486, 40)
	build_foot_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(build_foot_lbl)


## 填一个页签。
## 室外 / 室内：三行，每行一个分类（生存 / 防御 / 攻击），行里是卡片。
## 采集：一行三张卡 —— 伐木 / 拆废料 / 搜屋，不是工事，是干活。
func _fill_tab_box(box: VBoxContainer, tab: int) -> void:
	if tab == 2:
		_fill_gather_box(box)
		return
	for cat in CAT_ORDER:
		var row := HBoxContainer.new()
		row.custom_minimum_size = Vector2(486, 84)
		row.add_theme_constant_override("separation", 6)
		box.add_child(row)

		# 左边的分类标签
		var tag := VBoxContainer.new()
		tag.custom_minimum_size = Vector2(66, 84)
		tag.add_theme_constant_override("separation", 2)
		row.add_child(tag)
		var bar := ColorRect.new()
		bar.color = CAT_COLOR[cat]
		bar.custom_minimum_size = Vector2(58, 5)
		tag.add_child(bar)
		var cl := _label(cat, 15, CAT_COLOR[cat].lightened(0.30))
		cl.custom_minimum_size = Vector2(66, 24)
		tag.add_child(cl)

		# 右边的卡片
		var cards := HBoxContainer.new()
		cards.custom_minimum_size = Vector2(414, 84)
		cards.add_theme_constant_override("separation", 6)
		row.add_child(cards)
		for bid in _cat_items(tab, cat):
			cards.add_child(_make_card(bid, tab, _flat_index(tab, bid)))


## 采集页：一行三张卡。左边写「采集」，右边是三个动作。
func _fill_gather_box(box: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(486, 84)
	row.add_theme_constant_override("separation", 6)
	box.add_child(row)

	var tag := VBoxContainer.new()
	tag.custom_minimum_size = Vector2(66, 84)
	tag.add_theme_constant_override("separation", 2)
	row.add_child(tag)
	var bar := ColorRect.new()
	bar.color = GATHER_COLOR
	bar.custom_minimum_size = Vector2(58, 5)
	tag.add_child(bar)
	var cl := _label("采集", 15, GATHER_COLOR.lightened(0.30))
	cl.custom_minimum_size = Vector2(66, 24)
	tag.add_child(cl)

	var cards := HBoxContainer.new()
	cards.custom_minimum_size = Vector2(414, 84)
	cards.add_theme_constant_override("separation", 6)
	row.add_child(cards)
	for gid in sim.gather_order:
		cards.add_child(_make_card(gid, 2, _flat_index(2, gid)))

	# 这一页只有一行，下面那块空当写清楚规矩
	var tip2 := _label(
		"采集不花钱，但要时间 —— 点一下起个活，你得在旁边守着，它自己不走。\n"
		+ "采完地形也变了：树倒了、废铁拆了、屋子翻过了。\n"
		+ "采伐是在改地图，不是在捡垃圾。\n"
		+ "零件只有搜屋有，而一间屋只能搜一次 —— 高级工事的门槛就卡在这儿。",
		13, Color(0.68, 0.71, 0.74))
	tip2.position = Vector2(4, 96)
	tip2.size = Vector2(478, 90)
	tip2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(tip2)


## 一张卡片
func _make_card(bid: String, tab: int, idx: int) -> Button:
	var is_gather := tab == 2
	var bd: Dictionary = bdef.get(bid, {})
	if is_gather:
		bd = sim.gather_def.get(bid, {})
	var cat := String(bd.get("cat", "采集"))
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(128, 84)
	b.size = Vector2(128, 84)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.tooltip_text = str(bd.get("line", ""))
	b.pressed.connect(_on_card_pressed.bind(bid, tab, idx))

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.11, 0.11, 0.12, 0.95)
	sb.set_corner_radius_all(5)
	sb.set_border_width_all(1)
	sb.border_color = Color(0.30, 0.30, 0.32, 0.9)
	var pnl := Panel.new()
	pnl.set_anchors_preset(Control.PRESET_FULL_RECT)
	pnl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pnl.add_theme_stylebox_override("panel", sb)
	b.add_child(pnl)

	var icon := CardIcon.new()
	icon.id = bid
	icon.tint = (GATHER_COLOR if is_gather else CAT_COLOR[cat]).lightened(0.42)
	icon.position = Vector2((128.0 - 44.0) * 0.5, 5)
	icon.size = Vector2(44, 38)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(icon)

	var nm := _label(str(bd.get("name", "")), 15, Color(0.92, 0.90, 0.86))
	nm.position = Vector2(2, 45)
	nm.size = Vector2(124, 20)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(nm)

	# 底下那行字：工事写造价，采集写出货
	var cost := ""
	if is_gather:
		var yk := String(bd.get("yield_kind", "wood"))
		cost = "得 %s%d" % [str(RES_NAME.get(yk, yk)), int(bd.get("yield_amount", 1))]
	else:
		var cw := int(bd.get("wood", 0))
		var cs := int(bd.get("scrap", 0))
		var cp := int(bd.get("parts", 0))
		if cw > 0:
			cost += "木%d" % cw
		if cs > 0:
			cost += " 铁%d" % cs
		if cp > 0:
			cost += " 零件%d" % cp
	var cl := _label(cost, 13, Color(0.78, 0.72, 0.54))
	cl.position = Vector2(2, 64)
	cl.size = Vector2(124, 18)
	cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(cl)

	build_cards.append({"bid": bid, "tab": tab, "idx": idx, "btn": b,
		"sb": sb, "icon": icon, "cost": cl})
	return b


## 这一页里某个分类的工事
func _cat_items(tab: int, cat: String) -> Array[String]:
	var want := "out" if tab == 0 else "in"
	var out: Array[String] = []
	for bid in sim.border:
		var bd: Dictionary = bdef.get(bid, {})
		if String(bd.get("place", "out")) != want:
			continue
		if String(bd.get("cat", "生存")) != cat:
			continue
		out.append(bid)
	return out


## 这一页的卡片按「分类 → 分类」展平后的顺序。数字键按这个顺序来。
func _tab_flat(tab: int) -> Array[String]:
	var out: Array[String] = []
	if tab == 2:
		for gid in sim.gather_order:
			out.append(gid)
		return out
	for cat in CAT_ORDER:
		for bid in _cat_items(tab, cat):
			out.append(bid)
	return out


## 某件工事在这一页里的序号
func _flat_index(tab: int, bid: String) -> int:
	var f := _tab_flat(tab)
	return f.find(bid)


func _on_tab_pressed(tab: int) -> void:
	_set_build_tab(tab)


func _on_card_pressed(bid: String, tab: int, idx: int) -> void:
	build_tab = tab
	build_pick = idx
	_refresh_build_panel()


func _set_build_tab(tab: int) -> void:
	build_tab = clampi(tab, 0, TAB_COUNT - 1)
	build_pick = 0
	_refresh_build_panel()


func _make_over_panel() -> void:
	over_panel = Control.new()
	over_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	over_panel.visible = false
	hud.add_child(over_panel)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.03, 0.78)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	over_panel.add_child(dim)

	over_txt = _label("", 20, Color(0.90, 0.87, 0.82))
	over_txt.position = Vector2(340, 250)
	over_txt.size = Vector2(600, 240)
	over_txt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	over_panel.add_child(over_txt)


func _draw_cross() -> void:
	if over_panel.visible:
		return
	var m := get_viewport().get_mouse_position()
	var col := Color(0.92, 0.86, 0.70, 0.85)
	if _hit_mark > 0.0:
		col = Color(0.95, 0.35, 0.28, minf(1.0, _hit_mark * 5.0))
	var c := cross
	c.draw_line(m + Vector2(-9, 0), m + Vector2(-4, 0), col, 1.6)
	c.draw_line(m + Vector2(4, 0), m + Vector2(9, 0), col, 1.6)
	c.draw_line(m + Vector2(0, -9), m + Vector2(0, -4), col, 1.6)
	c.draw_line(m + Vector2(0, 4), m + Vector2(0, 9), col, 1.6)
	c.draw_circle(m, 1.1, col)


func _refresh_hud() -> void:
	var p := sim.player
	var hpr := clampf(float(p["hp"]) / float(p["hp_max"]), 0.0, 1.0)
	var str_ := clampf(float(p["stamina"]) / float(tune["player"]["stamina"]), 0.0, 1.0)
	hp_bar.size.x = 224.0 * hpr
	st_bar.size.x = 224.0 * str_
	hp_bar.color = Color(0.66, 0.14, 0.13, 0.92) if hpr > 0.35 else Color(0.78, 0.16, 0.10, 0.92)
	hp_txt.text = "生命 %d" % int(ceil(float(p["hp"])))

	wave_txt.text = sim.clock_text()
	var rname := sim.room_at(int(floor(float(p["x"]))), int(floor(float(p["y"]))))
	sub_txt.text = sim.phase_text() + ("　·　" + rname if rname != "" else "")
	site_txt.text = sim.site_text()
	var site_near := not sim.sites.is_empty() and bool(sim.sites[0].get("near", false))
	if not sim.sites.is_empty() and not site_near:
		site_txt.add_theme_color_override("font_color", Color(0.95, 0.48, 0.34))
	else:
		site_txt.add_theme_color_override("font_color", Color(0.96, 0.82, 0.42))
	# 施工进度条：8 格，亮了几格就是推进了几格
	var sp := sim.site_progress()
	var lit := 0
	if sp >= 0.0:
		lit = int(sp * 8.0 + 0.5)
	for i in range(site_slots.size()):
		var r := site_slots[i]
		r.visible = sp >= 0.0
		if i < lit:
			r.color = Color(0.98, 0.82, 0.32) if site_near else Color(0.95, 0.45, 0.30)
		else:
			r.color = Color(0.20, 0.18, 0.16, 0.85)
	kill_txt.text = "击杀 %d　爆头 %d" % [sim.kills, sim.headshots]
	res_txt.text = "木料 %d　废铁 %d" % [int(sim.res_stocks.get("wood", 0)), int(sim.res_stocks.get("scrap", 0))]

	var wd: Dictionary = wdef.get(str(p["wep"]), {})
	wep_txt.text = "%d/4　%s" % [sim.worder.find(str(p["wep"])) + 1, str(wd.get("name", ""))] if str(wd.get("kind", "")) == "ranged" else str(wd.get("name", ""))

	if str(wd.get("kind", "")) == "melee":
		ammo_txt.text = "不用弹药"
		ammo_txt.add_theme_color_override("font_color", Color(0.72, 0.70, 0.62))
		ammo_txt.add_theme_font_size_override("font_size", 22)
	elif float(p["reload_t"]) > 0.0:
		var k := 1.0 - float(p["reload_t"]) / float(wd["reload"])
		ammo_txt.text = "换弹 %d%%" % int(k * 100.0)
		ammo_txt.add_theme_color_override("font_color", Color(0.66, 0.60, 0.36))
		ammo_txt.add_theme_font_size_override("font_size", 19)
	else:
		ammo_txt.text = "%d / %d" % [int(p["mag"]), int(p["reserve"])]
		ammo_txt.add_theme_color_override("font_color", Color(0.95, 0.93, 0.88))
		ammo_txt.add_theme_font_size_override("font_size", 30)

	if _hit_flash > 0.0:
		over_panel.modulate.a = 1.0
	cross.queue_redraw()
	_refresh_build_panel()


func _refresh_build_panel() -> void:
	if build_panel == null:
		return
	build_panel.visible = build_mode
	if not build_mode:
		return

	# 手上的料和携带上限
	var w_cap := sim.carry_cap("wood")
	var s_cap := sim.carry_cap("scrap")
	var p_cap := sim.carry_cap("parts")
	build_stock_lbl.text = "木料 %d/%d　废铁 %d/%d　零件 %d/%d" % [
		int(sim.res_stocks.get("wood", 0)), w_cap,
		int(sim.res_stocks.get("scrap", 0)), s_cap,
		int(sim.res_stocks.get("parts", 0)), p_cap]

	# 页签
	for i in range(build_tab_btns.size()):
		var tb := build_tab_btns[i]
		var on := i == build_tab
		tb.add_theme_color_override("font_color",
			Color(0.10, 0.12, 0.11) if on else Color(0.66, 0.70, 0.72))
		tb.add_theme_stylebox_override("normal", _tab_style(on, false))
		tb.add_theme_stylebox_override("hover", _tab_style(on, true))
		tb.add_theme_stylebox_override("pressed", _tab_style(on, false))
	# 页签内容
	for i in range(build_boxes.size()):
		build_boxes[i].visible = i == build_tab

	# 卡片：选中态 + 买不买得起
	for c in build_cards:
		var sb: StyleBoxFlat = c["sb"]
		var icon: Control = c["icon"]
		var cl: Label = c["cost"]
		var sel := int(c["tab"]) == build_tab and int(c["idx"]) == build_pick
		# 采集不花钱 —— 买不买得起对它没意义
		var afford := true if int(c["tab"]) == 2 else sim.can_build(String(c["bid"]))
		if sel:
			sb.border_color = Color(0.98, 0.84, 0.42)
			sb.set_border_width_all(2)
		else:
			sb.border_color = Color(0.28, 0.29, 0.31, 0.9)
			sb.set_border_width_all(1)
		sb.bg_color = Color(0.17, 0.16, 0.13, 0.95) if sel else Color(0.10, 0.10, 0.11, 0.95)
		cl.add_theme_color_override("font_color",
			Color(0.82, 0.76, 0.56) if afford else Color(0.70, 0.36, 0.30))
		icon.set("dim", not afford)
		icon.queue_redraw()

	# 底部说明
	var flat := _tab_flat(build_tab)
	var cur := ""
	if build_pick >= 0 and build_pick < flat.size():
		if build_tab == 2:
			cur = String(sim.gather_def.get(flat[build_pick], {}).get("line", ""))
		else:
			cur = String(bdef.get(flat[build_pick], {}).get("line", ""))
	var lines: Array[String] = []
	if not sim.sites.is_empty():
		lines.append("手上有个工地没干完（%s）—— 同时只能开一个工" % sim.site_text())
	elif cur != "":
		lines.append(cur)
	lines.append("左键开工 · 右键拆（退一半料） · 1-6 选 · ← → 换页签 · B 关闭")
	build_foot_lbl.text = "\n".join(lines)


func _tab_style(on: bool, hover: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(4)
	sb.bg_color = Color(0.86, 0.72, 0.36, 0.92) if on else \
		(Color(0.16, 0.18, 0.20, 0.95) if not hover else Color(0.22, 0.25, 0.27, 0.95))
	sb.set_border_width_all(1)
	sb.border_color = Color(0.86, 0.72, 0.36, 0.9) if on else Color(0.30, 0.33, 0.36, 0.9)
	return sb


func _push_log(s: String) -> void:
	feed.append_text(s + "\n")
	if feed.get_line_count() > 6:
		feed.text = ""


# ══════════════════════════════════════════════════════════
#  生死
# ══════════════════════════════════════════════════════════

func _on_death() -> void:
	if death_t >= 0.0:
		return
	death_t = 0.0
	running = false
	_play_sound("hurt")
	var better_night := sim.night_index > best_night
	var better_kills := sim.kills > best_kills
	best_night = maxi(best_night, sim.night_index)
	best_kills = maxi(best_kills, sim.kills)
	_save_record()

	var mins := int(sim.t) / 60
	var secs := int(sim.t) % 60
	over_txt.text = "\n".join([
		"没熬到天亮。",
		"",
		"第 %d 天　熬过 %d 夜　击杀 %d　爆头 %d" % [sim.day_count, sim.night_index, sim.kills, sim.headshots],
		"命中率 %d%%　坚持 %d 分 %02d 秒" % [int(sim.accuracy() * 100.0), mins, secs],
		"",
		"最好成绩：熬过 %d 夜 / 击杀 %d%s" % [best_night, best_kills, "　（新）" if better_night or better_kills else ""],
		"",
		"按 R 重来",
	])
	over_panel.visible = true


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam_zoom = clampf(cam_zoom * 0.92, float(cam_cfg["zoom_min"]), float(cam_cfg["zoom_max"]))
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam_zoom = clampf(cam_zoom * 1.08, float(cam_cfg["zoom_min"]), float(cam_cfg["zoom_max"]))
		elif build_mode and death_t < 0.0:
			_update_hover()
			if hover_cell.x >= 0:
				if event.button_index == MOUSE_BUTTON_LEFT:
					_do_build(hover_cell.x, hover_cell.y)
				elif event.button_index == MOUSE_BUTTON_RIGHT:
					sim.remove_at(hover_cell.x, hover_cell.y)
		return

	if not (event is InputEventKey) or not event.pressed or event.echo:
		return

	# 建造模式下 1-6 选的是工事，不是武器。
	# 数字键按**当前页签内**的顺序来 —— 页签是过滤器，键位跟着它走。
	# 室内页现在有六张卡（储物架/草铺/工具箱/门闩/铁闸门/弩台），所以要排到 6。
	if build_mode:
		match event.keycode:
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6:
				var n := 1
				if event.keycode == KEY_2:
					n = 2
				elif event.keycode == KEY_3:
					n = 3
				elif event.keycode == KEY_4:
					n = 4
				elif event.keycode == KEY_5:
					n = 5
				elif event.keycode == KEY_6:
					n = 6
				build_pick = n - 1
				_refresh_build_panel()
				return
			KEY_LEFT:
				_set_build_tab((build_tab + TAB_COUNT - 1) % TAB_COUNT)
				return
			KEY_RIGHT:
				_set_build_tab((build_tab + 1) % TAB_COUNT)
				return
			KEY_B:
				build_mode = false
				return
			KEY_ESCAPE:
				build_mode = false
				return

	match event.keycode:
		KEY_1:
			sim.select_slot(0)
		KEY_2:
			sim.select_slot(1)
		KEY_3:
			sim.select_slot(2)
		KEY_4:
			sim.select_slot(3)
		KEY_R:
			if death_t >= 0.0:
				_seed = 0
				_start_run()
		KEY_B:
			if death_t < 0.0:
				build_mode = not build_mode
				_push_log("[color=#8fd0b8]%s[/color]" % ("开始建造 —— 1~8 选，左键放，右键拆" if build_mode else "关闭建造"))
		KEY_P:
			if death_t < 0.0:
				paused = not paused
				_push_log("[color=#8fa0b0]%s[/color]" % ("暂停" if paused else "继续"))
		KEY_M:
			muted = not muted
			_push_log("[color=#8fa0b0]静音 %s[/color]" % ("开" if muted else "关"))
		KEY_F2:
			# 调试补料：给张老师放开手测建造用。可以连按。
			var g := 30
			sim.res_stocks["wood"] = int(sim.res_stocks.get("wood", 0)) + g
			sim.res_stocks["scrap"] = int(sim.res_stocks.get("scrap", 0)) + g
			_push_log("[color=#8fd0b8]补料 %d 木料 / %d 废铁[/color]" % [g, g])


func _do_build(gx: int, gy: int) -> void:
	var flat := _tab_flat(build_tab)
	if build_pick < 0 or build_pick >= flat.size():
		return
	if build_tab == 2:
		sim.scavenge_at(gx, gy, flat[build_pick])
		return
	sim.build_at(gx, gy, flat[build_pick])


# ══════════════════════════════════════════════════════════
#  音频：全部现合成，工程里一个音频文件都没有
# ══════════════════════════════════════════════════════════

func _make_audio() -> void:
	for k in tune["sound"].keys():
		snd[k] = _make_tone(str(k), tune["sound"][k])
	for _i in range(8):
		var p := AudioStreamPlayer.new()
		add_child(p)
		players.append(p)


func _make_tone(kind: String, cfg: Dictionary) -> AudioStreamWAV:
	var rate := 22050
	var dur := float(cfg["dur"])
	var decay := float(cfg["decay"])
	var n := int(rate * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	var pr := RandomNumberGenerator.new()
	pr.seed = hash(kind)
	for i in range(n):
		var t := float(i) / rate
		var env: float = exp(-t * decay)
		var f := 0.0
		match kind:
			"shot":
				f = sin(TAU * (160.0 * exp(-t * 11.0)) * t) * 0.65 + pr.randf_range(-1.0, 1.0) * 0.55 * exp(-t * 46.0)
			"swing":
				# 破空声：噪声扫过去，没有音高，就是「呼」的一下
				f = pr.randf_range(-1.0, 1.0) * (0.35 + 0.65 * sin(t * 180.0)) * (1.0 - t / 0.14)
			"thud":
				f = sin(TAU * (95.0 * exp(-t * 14.0)) * t) * 0.9 + pr.randf_range(-1.0, 1.0) * 0.3
			"hit":
				f = sin(TAU * 430.0 * t) * 0.45 + pr.randf_range(-1.0, 1.0) * 0.40
			"kill":
				f = sin(TAU * (210.0 * exp(-t * 8.0)) * t) * 0.8 + pr.randf_range(-1.0, 1.0) * 0.25 * exp(-t * 30.0)
			"hurt":
				f = sin(TAU * 165.0 * t) * 0.7 + sin(TAU * 98.0 * t) * 0.4
			"reload":
				f = sin(TAU * 940.0 * t) * 0.5
			"empty":
				f = sin(TAU * 1900.0 * t) * 0.35 + pr.randf_range(-1.0, 1.0) * 0.25
			"wave":
				f = sin(TAU * 112.0 * t) * 0.55 + sin(TAU * 56.0 * t) * 0.35
			"build":
				# 敲木头：几记闷响
				f = sin(TAU * 150.0 * t) * 0.5 + pr.randf_range(-1.0, 1.0) * 0.45 * exp(-t * 22.0)
			"bhit":
				# 丧尸撞工事：又闷又硬
				f = sin(TAU * 78.0 * t) * 0.8 + pr.randf_range(-1.0, 1.0) * 0.35 * exp(-t * 40.0)
			"burn":
				# 晨光：一片嘶嘶声
				f = pr.randf_range(-1.0, 1.0) * 0.5 * exp(-t * 3.2) + sin(TAU * 320.0 * t) * 0.2
		var v := int(clampf(f * env * 0.9, -1.0, 1.0) * 32000.0)
		data.encode_s16(i * 2, v)
	var st := AudioStreamWAV.new()
	st.format = AudioStreamWAV.FORMAT_16_BITS
	st.mix_rate = rate
	st.stereo = false
	st.data = data
	return st


func _tick_audio() -> void:
	# 心跳：血低于三成就一下一下地顶
	var p := sim.player
	if float(p["hp"]) > 0.0 and float(p["hp"]) < float(p["hp_max"]) * 0.3 and not muted:
		_acc -= get_process_delta_time()
		if _acc <= 0.0:
			_acc = 1.05 - (float(p["hp"]) / float(p["hp_max"])) * 0.5
			_play_sound("hurt", -8.0)


func _play_sound(kind: String, db := 0.0) -> void:
	if muted or players.is_empty():
		return
	if not snd.has(kind):
		return
	var stream: Variant = snd[kind]
	if stream == null:
		return
	var cfg: Dictionary = tune["sound"].get(kind, {})
	var vol := linear_to_db(maxf(0.0001, float(cfg.get("vol", 0.4)))) + db
	var p := players[p_idx]
	p_idx = (p_idx + 1) % players.size()
	p.stream = stream
	p.volume_db = vol
	p.play()


# ══════════════════════════════════════════════════════════
#  记录
# ══════════════════════════════════════════════════════════

## 退出时把正在响的音效停掉。
## 不然 AudioStreamWAV / AudioStreamPlaybackWAV 会在退出时报
## "N ObjectDB instances were leaked at exit" —— 音效是现合成的，
## snd 字典一直攥着这些流，不主动放掉就漏。
func _exit_tree() -> void:
	for p in players:
		if p != null and is_instance_valid(p):
			p.stop()
	players.clear()
	snd.clear()


func _load_record() -> void:
	var cf := ConfigFile.new()
	var path := str(tune["save"]["path"])
	if cf.load(path) != OK:
		return
	best_night = int(cf.get_value(str(tune["save"]["section"]), "night", 0))
	best_kills = int(cf.get_value(str(tune["save"]["section"]), "kills", 0))


func _save_record() -> void:
	var cf := ConfigFile.new()
	var s := str(tune["save"]["section"])
	cf.set_value(s, "night", best_night)
	cf.set_value(s, "kills", best_kills)
	cf.save(str(tune["save"]["path"]))


# ══════════════════════════════════════════════════════════
#  工具（和青石镇一致的一组小函数）
# ══════════════════════════════════════════════════════════

func _mat(c: Color, rough: float = 0.85) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


func _add(parent: Node3D, mesh: PrimitiveMesh, at: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = at
	parent.add_child(mi)
	return mi


## 一条檐被门断开之后剩下的几段。gap < 0 表示门不在这条檐上。
## 返回每段的 [起, 止]（沿檐的方向）。
func _eave_segs(a0: float, a1: float, gap: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if gap < 0.0:
		out.append(Vector2(a0, a1))
		return out
	var g0 := gap - 0.62
	var g1 := gap + 0.62
	if g0 - a0 > 0.2:
		out.append(Vector2(a0, g0))
	if a1 - g1 > 0.2:
		out.append(Vector2(g1, a1))
	return out


## 加一个方块。**每次都新建网格。**
##
## BoxMesh 是共享资源：改了 size，之前已经 add 进场景、用着同一个
## BoxMesh 的那些实例会**一起**被改掉。
## 踩过两次：
##   · 屋顶四条檐面共用一个 BoxMesh，改完 size 后面两条把前面两条也改了，
##     房子边上凭空多出两条竖板 —— 查了两轮才看出不是模型错、是资源被共享。
##   · 医药箱上那个红十字，第二根横杠把第一根的方向也改了。
## 所以：尺寸不一样，就老老实实各建各的网格。
func _add_box(parent: Node3D, size: Vector3, at: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	return _add(parent, m, at, mat)


func _label(txt: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 4)
	if font:
		l.add_theme_font_override("font", font)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


# ══════════════════════════════════════════════════════════
#  调试自检：--shot=秒 --dump=秒 --wave=N --seed=N --demo
# ══════════════════════════════════════════════════════════

func _dev_hooks(d: float) -> void:
	if death_t >= 0.0:
		death_t += d
		if death_t > 1.4 and not over_panel.visible:
			over_panel.visible = true
	if _shot_at > 0.0 and sim.t >= _shot_at:
		_shot_at = -1.0
		var img := get_viewport().get_texture().get_image()
		img.save_png(_shot_out)
		print("[shot] ", ProjectSettings.globalize_path(_shot_out))
	if _dump_at > 0.0 and sim.t >= _dump_at:
		_dump_at = -1.0
		print("[dump] 第%d天/第%d夜 阶段=%s 击杀=%d 射击=%d 命中=%d hp=%.0f 场上=%d 料=%d 建=%d t=%.1f"
			% [sim.day_count, sim.night_index, sim.day_phase, sim.kills, sim.shots, sim.hits,
				sim.player["hp"], sim.zombies.size(), sim.res_stocks["wood"] + sim.res_stocks["scrap"],
				sim.buildings.size(), sim.t])
		print("[dump] 主屋=", sim.main_house, " 玩家=", sim.player_pos(),
			" 房数=", sim.houses.size(), " 门数=", sim.house_doors.size(),
			" 镜头=", cam_pivot, " 缩放=", cam_zoom)
		_dump_house_map()


## 主屋附近的地形图：# 墙  . 屋里  D 门  空地
## 调室内建造的时候最需要看的就是这张图。
func _dump_house_map() -> void:
	var mh: Rect2i = sim.main_house
	if mh.size == Vector2i.ZERO:
		return
	for gy in range(mh.position.y - 3, mh.position.y + mh.size.y + 3):
		var row := ""
		for gx in range(mh.position.x - 3, mh.position.x + mh.size.x + 3):
			if gx < 0 or gy < 0 or gx >= sim.map_w or gy >= sim.map_h:
				row += "?"
				continue
			var idx := gy * sim.map_w + gx
			if sim.door_cells.has(idx):
				row += "D"
			elif sim.indoor[idx] == 1:
				row += "."
			elif sim.grid[idx] == 1:
				row += "#"
			else:
				row += " "
		print("[map] ", row)
