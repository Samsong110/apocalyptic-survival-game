# ══════════════════════════════════════════════════════════════════
#  sim.gd — 纯模拟核心（不碰任何节点）
#
#  规矩和 260929_文字修仙游戏《SIM CORE》一个意思：
#  这个文件里没有 Node、没有 Mesh、没有 Camera、没有 Input。
#  它只吃一个 Dictionary（data/tune.json），吐出一个状态。
#  所以它能 headless 跑 —— tools/selftest.gd 就是这么验的。
#
#  主场景（main.gd）只干三件事：
#      把 tune 喂进来 → 每帧 step() → 把 state 画出来。
#
#  输入也不是它自己读，而是主场景往这几个字段里塞：
#      move_in / aim / want_fire / want_reload / want_dash
#  它只回吐 events（Array of Dictionary），主场景每帧抽干。
# ══════════════════════════════════════════════════════════════════
class_name Sim
extends RefCounted

# ── 地图 ────────────────────────────────────────────────
var map_w := 54
var map_h := 40
var grid: PackedByteArray = PackedByteArray()   # 0 = 通路，1 = 障碍（房子/树/篱笆）
var tile_kind: PackedByteArray = PackedByteArray()  # 地面上画什么：草地/土路/院子/田
var obs_kind: PackedByteArray = PackedByteArray()   # 障碍长什么样：房/篱笆/树/柴垛
var rooms: Array[Rect2i] = []       # = houses 的别名，老代码还在用
var houses: Array[Rect2i] = []
var props: Array[Dictionary] = []    # 村里的零碎（水井、稻草人…），各占一格
var indoor: PackedByteArray = PackedByteArray()  # 1 = 室内格（能走，但有顶）
var door_cells: Dictionary = {}      # 门格索引 → true。门闩只能闩这儿
var house_doors: Array[Vector2i] = [] # 每栋房子的门格位置
var door_out: Array[Vector2i] = []   # 每道门朝外那一格（院子方向、丧尸出门的方向）
var yard_cells: Dictionary = {}      # 院子格索引 → true。院里不长树、不堆废料
var custom_houses: Array[Dictionary] = []   # 自己设计的房子（房子编辑器导出的）
var custom_fine: Array[Dictionary] = []     # 自定义房子的细网格（10cm 一格）
var custom_house_idx: Array[int] = []       # 哪些房子编号是自定义的（不套 1 米大屋顶）

# 细网格的字符码（跟 house_model.gd 的字符表一致）
const CH_EDGE := 35     # #
const CH_INNER := 124   # |
const CH_DOOR := 43     # +
const CH_WIN := 87      # W
const CH_FLOOR := 46    # .
var door_frames: Array[Dictionary] = []     # 所有门格 {x, y, hw}
var house_rooms: Array[Dictionary] = []     # 房间 {house, x, y, w, h, name}
var main_house := Rect2i()           # 营地旁那栋大屋 —— 据点

const TK_GRASS := 0
const TK_PATH := 1
const TK_YARD := 2
const TK_FIELD := 3
const TK_FLOOR := 4

const OK_BUILDING := 0
const OK_FENCE := 1
const OK_TREE := 2
const OK_HAY := 3
const OK_SCRAP := 4          # 废料堆：能拆出废铁，拆完那格就能走了
const OK_WINDOW := 6         # 窗：矮墙 + 玻璃，挡路但透光

# ── 进程 ────────────────────────────────────────────────
#  昼夜替代了原来的「波次 / 喘息」两段式：
#  白天捡料建造，黄昏备战，夜里尸潮，天亮清场。
var t := 0.0
var over := false

# ── 昼夜 ────────────────────────────────────────────────
var day_count := 1
var day_phase := "day"       # day | dusk | night | dawn
var phase_t := 0.0           # 当前时段已过秒数
var phase_len := 1.0         # 当前时段总长
var night_index := 0         # 第几夜（0 = 还没熬过夜）
var night_spawn_t := 0.0
var res_refresh_t := 0.0
var burned := 0              # 晨光烧掉的只数
var bld_hits := 0            # 丧尸撞工事的次数

# ── 建造 ────────────────────────────────────────────────
var buildings: Array[Dictionary] = []      # {id, x, y, hp, ...}
var sites: Array[Dictionary] = []         # 正在施工的工地 {id, x, y, t, ...}
var built_done := 0                        # 累计建成的件数
# 0 = 空地；1 = 路障（挡路 + 挡视线）；2 = 尖桩（只挡路）
var build_grid: PackedByteArray = PackedByteArray()

# ── 资源 ────────────────────────────────────────────────
var res_nodes: Array[Dictionary] = []      # 地图上的料堆
var res_spawned := 0                       # 累计刷出的料堆数（补料也算）
var res_collected := 0                     # 累计捡到的份数
var res_stocks := {"wood": 0, "scrap": 0}

# ── 营地 ────────────────────────────────────────────────
var camp := Vector2.ZERO        # 开局站的地方，工事位围着它排

# ── 战绩 ────────────────────────────────────────────────
var kills := 0
var headshots := 0
var shots := 0
var hits := 0
# 远程专用：近战贴脸砍本来就打不空，混在一起算命中率没有意义
var rshots := 0
var rhits := 0
var started := false

# ── 实体 ────────────────────────────────────────────────
var player: Dictionary = {}
var zombies: Array[Dictionary] = []
var pickups: Array[Dictionary] = []

# ── 只影响画面、不影响判定的状态（主场景拿去画）─────────
var particles: Array[Dictionary] = []
var decals: Array[Dictionary] = []
var tracers: Array[Dictionary] = []
var shake := 0.0
var events: Array[Dictionary] = []
var msg := ""
var msg_t := 0.0

# ── 输入（主场景塞进来）────────────────────────────────
var move_in := Vector2.ZERO
var aim := Vector2.ZERO
var want_fire := false
var want_reload := false
var want_dash := false

# ── 内部 ────────────────────────────────────────────────
var tune: Dictionary = {}
var zdef: Dictionary = {}
var wdef: Dictionary = {}
var worder: Array[String] = []
var bdef: Dictionary = {}
var border: Array[String] = []
var gather_def: Dictionary = {}          # 采集动作：伐木 / 拆废料 / 搜屋
var gather_order: Array[String] = []
var house_looted: Dictionary = {}       # 屋子序号 → 搜过几次
var rng := RandomNumberGenerator.new()
var _uid := 1
const MIN_ROOMS := 8

# 流场：每格到主角的最短步数。丧尸不会拐弯，硬追会撞死在墙上，
# 波次就永远打不完 —— 所以每逢主角换格就重算一次 BFS，
# 丧尸顺着梯度走。有直视目标的场合仍然直走，别走成一堆方块。
var flow: PackedInt32Array = PackedInt32Array()
var flow_gx := -1
var flow_gy := -1
var flow_t := 0.0
const FLOW_EVERY := 0.18


# ══════════════════════════════════════════════════════════
#  开局
# ══════════════════════════════════════════════════════════

func setup(cfg: Dictionary, seed_val: int = 0) -> void:
	tune = cfg
	rng.seed = seed_val if seed_val != 0 else int(Time.get_unix_time_from_system() * 1000.0) & 0x7fffffff

	zdef.clear()
	for d in cfg["zombies"]:
		var dd: Dictionary = d
		zdef[String(dd["id"])] = dd

	wdef.clear()
	worder.clear()
	for w in cfg["weapons"]:
		var wd: Dictionary = w
		wdef[String(wd["id"])] = wd
		worder.append(String(wd["id"]))
	worder.sort_custom(func(a, b): return int(wdef[a]["unlock_day"]) < int(wdef[b]["unlock_day"]))

	bdef.clear()
	border.clear()
	for b in cfg["build"]["items"]:
		var bd: Dictionary = b
		bdef[String(bd["id"])] = bd
		border.append(String(bd["id"]))

	gather_def.clear()
	gather_order.clear()
	for g in cfg["build"].get("gather", []):
		var gd: Dictionary = g
		gather_def[String(gd["id"])] = gd
		gather_order.append(String(gd["id"]))

	map_w = int(cfg["map"]["w"])
	map_h = int(cfg["map"]["h"])
	_gen_map()

	# 主角落在村口的土路上。土路优先，其次离村子中心近的。
	var bx := map_w / 2
	var by := map_h / 2
	var bd := 1e20
	for gy in range(2, map_h - 2):
		for gx in range(2, map_w - 2):
			if grid[gy * map_w + gx] != 0:
				continue
			# 营地要落在屋外。屋里是据点，开局就该站在门口看着它。
			if indoor[gy * map_w + gx] == 1:
				continue
			# 土路的权重高：同样远，路上的格子优先
			var wgt := 3.0 if tile_kind[gy * map_w + gx] == TK_PATH else 1.0
			var d := Vector2(gx - map_w * 0.5, gy - map_h * 0.5).length() / wgt
			if d < bd:
				bd = d
				bx = gx
				by = gy

	var pc := Vector2(bx + 0.5, by + 0.5)
	camp = pc                     # 营地 = 开局站的地方
	var pw: Dictionary = cfg["player"]
	player = {
		"x": pc.x, "y": pc.y,
		"aim_a": 0.0,
		"hp": float(pw["hp"]), "hp_max": float(pw["hp_max"]),
		"stamina": float(pw["stamina"]),
		"dash_t": 0.0, "dash_cd": 0.0, "dash_a": 0.0,
		"rest_t": 0.0,
		"fire_cd": 0.0, "reload_t": 0.0, "reload_done": false,
		"wep": "blade", "bag": {},       # bag: 每把枪各自的弹匣/备弹
		"mag": 0, "reserve": 0,
		"spread": 0.0, "swing": 0.0,
		"moving": false, "hurt_t": 0.0, "walk": 0.0,
	}
	_switch_weapon("blade")
	aim = pc + Vector2(4, 0)
	# 先把流场开好，免得头十几帧 _ensure_flow 还没轮到重算，
	# _flow_dir 就去读一个空数组（越界）
	flow.resize(map_w * map_h)
	flow.fill(-1)
	flow_gx = -1
	flow_gy = -1
	flow_t = 0.0

	# 昼夜：开局是第 1 天的白天
	day_count = 1
	day_phase = "day"
	phase_t = 0.0
	phase_len = float(cfg["cycle"]["day_len"])
	night_index = 0
	night_spawn_t = 0.0
	burned = 0

	# 建造
	buildings.clear()
	sites.clear()
	built_done = 0
	build_grid.resize(map_w * map_h)
	build_grid.fill(0)

	# 资源
	res_nodes.clear()
	res_refresh_t = 0.0
	res_spawned = 0
	res_collected = 0
	res_stocks = {"wood": int(cfg["build"].get("start_wood", 0)), "scrap": int(cfg["build"].get("start_scrap", 0)),
		"parts": int(cfg["build"].get("start_parts", 0))}
	_spawn_resource_nodes()

	over = false
	started = false


## 从第 n 夜开始（调试 / 快速看后期节奏用）
func jump_to_wave(n: int) -> void:
	night_index = maxi(1, n)
	day_phase = "night"
	phase_t = 0.0
	phase_len = float(tune["cycle"]["night_len"])
	night_spawn_t = 0.0
	for z in zombies:
		if not z["dead"]:
			z["dead"] = true
			z["dead_t"] = 0.01


# ══════════════════════════════════════════════════════════
#  主循环
# ══════════════════════════════════════════════════════════

func step(delta: float) -> void:
	if over:
		return
	var d := minf(delta, 0.05)
	if not started:
		started = true
	t += d

	_tick_player(d)
	_tick_weapon(d)
	_tick_cycle(d)
	_tick_sites(d)
	_ensure_flow(d)
	_tick_zombies(d)
	_separate()
	_tick_traps(d)
	_tick_turrets(d)
	_tick_pickups(d)
	_tick_fx(d)
	_reap()

	shake = maxf(0.0, shake - d * float(tune["camera"]["shake_decay"]) * 4.0)
	msg_t = maxf(0.0, msg_t - d)


# ══════════════════════════════════════════════════════════
#  主角
# ══════════════════════════════════════════════════════════

func _tick_player(d: float) -> void:
	var pw: Dictionary = tune["player"]

	var to_aim := aim - Vector2(player["x"], player["y"])
	if to_aim.length() > 0.05:
		player["aim_a"] = to_aim.angle()

	var dir := move_in
	if dir.length() > 1.0:
		dir = dir.normalized()

	# 冲刺
	player["dash_cd"] = maxf(0.0, float(player["dash_cd"]) - d)
	if want_dash and float(player["dash_cd"]) <= 0.0 and float(player["stamina"]) >= float(pw["stamina_cost"]):
		var da := dir.angle() if dir.length() > 0.1 else float(player["aim_a"])
		player["dash_t"] = float(pw["dash_time"])
		player["dash_a"] = da
		player["dash_cd"] = float(pw["dash_cd"])
		player["stamina"] = float(player["stamina"]) - float(pw["stamina_cost"])
		player["rest_t"] = float(pw["stamina_delay"])

	if float(player["stamina"]) < float(pw["stamina"]):
		player["rest_t"] = maxf(0.0, float(player["rest_t"]) - d)
		if float(player["rest_t"]) <= 0.0:
			var regen := float(pw["stamina_regen"]) * _bed_mult()
			player["stamina"] = minf(float(pw["stamina"]), float(player["stamina"]) + regen * d)

	var spd := float(pw["speed"])
	if float(player["dash_t"]) > 0.0:
		player["dash_t"] = maxf(0.0, float(player["dash_t"]) - d)
		spd = float(pw["dash_speed"])
		dir = Vector2(cos(float(player["dash_a"])), sin(float(player["dash_a"])))

	_move_axis(player, Vector2(player["x"], player["y"]) + dir * spd * d, float(pw["radius"]))

	player["moving"] = dir.length() > 0.05
	if player["moving"]:
		player["walk"] = float(player["walk"]) + d * spd * 1.5
	player["hurt_t"] = maxf(0.0, float(player["hurt_t"]) - d)


# ══════════════════════════════════════════════════════════
#  武器
#
#  刀 → 钢管 → 手枪 → 霰弹枪，按波次里程碑解锁。
#  但**不是白送**：到点把武器扔到附近地上，得自己去捡；
#  没捡到下一波还会再扔一次（见 _offer_weapon）—— 不给死循环。
#
#  近战和远程是两套判定，不是同一个数值放大缩小：
#  刀砍的是「面前那个扇形里的每一个」，枪打的是「一条射线上最近的那一个」。
# ══════════════════════════════════════════════════════════

func _wep() -> Dictionary:
	return wdef[String(player["wep"])]


func _tick_weapon(d: float) -> void:
	player["fire_cd"] = maxf(0.0, float(player["fire_cd"]) - d)
	player["swing"] = maxf(0.0, float(player["swing"]) - d)
	player["reload_done"] = false
	var w := _wep()

	# 近战不吃子弹，也没有弹道散布这回事
	if String(w["kind"]) == "melee":
		player["spread"] = 0.0
		if want_fire and float(player["fire_cd"]) <= 0.0:
			_swing(w)
		return

	player["spread"] = maxf(float(w["spread_min"]), float(player["spread"]) - float(w["spread_decay"]) * d)

	if float(player["reload_t"]) > 0.0:
		player["reload_t"] = maxf(0.0, float(player["reload_t"]) - d)
		if float(player["reload_t"]) <= 0.0:
			var need := int(w["mag_max"]) - int(player["mag"])
			var take := mini(need, int(player["reserve"]))
			player["mag"] = int(player["mag"]) + take
			player["reserve"] = int(player["reserve"]) - take
			player["reload_done"] = true
		return

	if want_reload and int(player["reserve"]) > 0 and int(player["mag"]) < int(w["mag_max"]):
		player["reload_t"] = float(w["reload"])
		events.append({"k": "reload"})
		return

	if want_fire and float(player["fire_cd"]) <= 0.0:
		if int(player["mag"]) > 0:
			_shoot(w)
		elif int(player["reserve"]) > 0:
			player["reload_t"] = float(w["reload"])
			events.append({"k": "reload"})
		else:
			player["fire_cd"] = 0.4
			events.append({"k": "empty"})


func _shoot(w: Dictionary) -> void:
	player["mag"] = int(player["mag"]) - 1
	player["fire_cd"] = float(w["fire_cd"])
	shots += 1
	rshots += 1
	player["spread"] = minf(float(w["spread_max"]), float(player["spread"]) + float(w["spread_step"]))
	var nd := float(w["noise"])
	# 一次扣扳机只算一发，哪怕霰弹枪打中三个 —— 否则 hits/shots 能算出 280%
	var connected := false
	for _p in range(int(w.get("pellets", 1))):
		if _one_pellet(w, nd):
			connected = true
	if connected:
		hits += 1
		rhits += 1


func _one_pellet(w: Dictionary, noise_r: float) -> bool:
	var a := float(player["aim_a"]) + rng.randf_range(-1.0, 1.0) * float(player["spread"])
	var dir := Vector2(cos(a), sin(a))
	var origin := Vector2(player["x"], player["y"]) + dir * float(w["muzzle"])
	var ap := aim          # 准星指着的那一点，爆头判定看它
	var maxd := float(w["range"])
	var best_d := maxd
	var best_z: Variant = null
	var best_head := false

	for zz in zombies:
		var z: Dictionary = zz
		if z["dead"]:
			continue
		var r := _zrad(z)
		var bc := Vector2(z["x"], z["y"])
		# 身体：射线上最近的那个
		var pb := _ray_circle(origin, dir, bc, r + 0.05)
		# 头：准星得落在头那一小片上
		var head := _head_hit(ap, z)
		if pb > 0.0 and not head and pb < best_d:
			best_d = pb
			best_z = z
			best_head = false
		if head:
			var ph := _ray_circle(origin, dir, _head_c(z), r * 0.42)
			if ph > 0.0 and ph < best_d:
				best_d = ph
				best_z = z
				best_head = true

	var endp := origin + dir * maxd
	if best_z == null:
		endp = origin + dir * _wall_hit(origin, dir, maxd)
	else:
		endp = origin + dir * best_d

	tracers.append({"a": origin, "b": endp, "t": float(tune["fx"]["tracer_life"])})
	events.append({"k": "shot", "a": origin, "b": endp})
	shake = maxf(shake, 0.22)

	# 枪声把附近的都招过来
	for zz in zombies:
		var z2: Dictionary = zz
		if z2["dead"]:
			continue
		if Vector2(z2["x"], z2["y"]).distance_to(Vector2(player["x"], player["y"])) <= noise_r:
			z2["alert"] = float(tune["zombie"]["alert_time"])
			z2["lx"] = player["x"]
			z2["ly"] = player["y"]

	if best_z != null:
		_damage_z(best_z, float(w["dmg"]) * _dmg_mult(best_z, best_head), best_head, dir, float(w["knock"]))
		return true
	_sparks(endp, dir)
	events.append({"k": "miss", "at": endp})
	return false


## 一刀扇过去。命中的不是一个，是准星那个扇形里的每一个。
func _swing(w: Dictionary) -> void:
	player["fire_cd"] = float(w["fire_cd"])
	player["swing"] = 0.26
	shots += 1
	events.append({"k": "swing"})

	var a := float(player["aim_a"])
	var dir := Vector2(cos(a), sin(a))
	var origin := Vector2(player["x"], player["y"])
	var reach := float(w["range"])
	var half := deg_to_rad(float(w["arc"])) * 0.5
	var any := false

	for zz in zombies:
		var z: Dictionary = zz
		if z["dead"]:
			continue
		var dv := Vector2(z["x"], z["y"]) - origin
		var d := dv.length()
		var r := _zrad(z)
		if d > reach + r:
			continue
		if d > 0.08 and absf(wrapf(dv.angle() - a, -PI, PI)) > half:
			continue
		# 隔着墙砍不到
		if not _los(origin.x, origin.y, z["x"], z["y"]):
			continue
		var head := _head_hit(aim, z)
		_damage_z(z, float(w["dmg"]) * _dmg_mult(z, head), head, (dv / d if d > 0.001 else dir), float(w["knock"]))
		any = true

	if any:
		hits += 1
		events.append({"k": "thud"})
		shake = maxf(shake, 0.18)


## 头在身前多远（按半径算）。头得明显探出身体外面，
## 不然「瞄身子」和「瞄头」分不开。
const HEAD_FWD := 0.75


func _head_c(z: Dictionary) -> Vector2:
	var r := _zrad(z)
	var fa := float(z["face"])
	return Vector2(z["x"], z["y"]) + Vector2(cos(fa), sin(fa)) * r * HEAD_FWD


## 爆头判定：**看准星落在哪儿**，不看射线有没有擦到。
##
## 早先用的是「射线碰到头就算爆头」。那是错的 —— 头就画在身体正前方，
## 玩家瞄身体中心的射线必然从头上过，等于瞄身子也必爆头，
## 爆头加成直接变成白送。改成看准星点离头有多远：
## 得真的把准星放到头那一小片上才算。
func _head_hit(ap: Vector2, z: Dictionary) -> bool:
	var r := _zrad(z)
	return ap.distance_to(_head_c(z)) < r * 0.42


## 爆头加成 / 壮尸躯干的抗打减免。别的武器表没这两项就按 1.0 算。
func _dmg_mult(z: Dictionary, head: bool) -> float:
	if head:
		return float(_wep()["head_mult"])
	var cut: Dictionary = tune["zombie"]["body_dmg_cut"]
	if cut.has(String(z["id"])):
		return float(cut[String(z["id"])])
	return 1.0


## 所有伤害走这一条。别处不许直接改 z["hp"]
## 注意：这里**不**动 hits —— 一次攻击砍中三个也只算一发，
## 那是 _shoot / _swing 的账。见 _damage_z 的调用方。
func _damage_z(z: Dictionary, dmg: float, head: bool, dir: Vector2, knock: float) -> void:
	z["hp"] = float(z["hp"]) - dmg
	z["hit_t"] = 0.16
	z["kx"] = float(z["kx"]) + dir.x * knock
	z["ky"] = float(z["ky"]) + dir.y * knock
	if head:
		headshots += 1
	var at := Vector2(z["x"], z["y"])
	events.append({"k": "head" if head else "hit", "at": at,
		"n": at + Vector2(rng.randf_range(-0.2, 0.2), rng.randf_range(-0.2, 0.2))})
	_blood(at, 8 if head else 5)
	if float(z["hp"]) <= 0.0:
		_kill(z)


# ── 换武器 ──────────────────────────────────────────────

func _stash_ammo() -> void:
	var bag: Dictionary = player["bag"]
	var cur := String(player["wep"])
	var b: Dictionary = bag.get(cur, {"mag": int(player["mag"]), "reserve": int(player["reserve"])})
	b["mag"] = int(player["mag"])
	b["reserve"] = int(player["reserve"])
	bag[cur] = b


func _switch_weapon(id: String) -> void:
	if String(player["wep"]) == id or not wdef.has(id):
		return
	_stash_ammo()
	player["wep"] = id
	var w: Dictionary = wdef[id]
	var bag: Dictionary = player["bag"]
	if not bag.has(id):
		bag[id] = {"mag": int(w.get("mag", 0)), "reserve": int(w.get("reserve", 0))}
	var b: Dictionary = bag[id]
	player["mag"] = int(b["mag"])
	player["reserve"] = int(b["reserve"])
	player["reload_t"] = 0.0
	player["spread"] = float(w.get("spread_min", 0.0))
	# 拔枪有半秒空档 —— 换武器不许是无缝的
	player["fire_cd"] = maxf(float(player["fire_cd"]), 0.30)
	events.append({"k": "wep", "id": id})
	_say("拿起 %s" % String(w["name"]), 2.2)


func owns(id: String) -> bool:
	return (player["bag"] as Dictionary).has(id)


## 数字键 1/2/3/4 换武器。没拿到的槽位不算数。
func select_slot(n: int) -> void:
	if n < 0 or n >= worder.size():
		return
	var id := worder[n]
	if not owns(id):
		return
	_switch_weapon(id)


## 天亮时把下一件武器扔到营地附近。捡不到，下天天亮还会再扔。
## 武器阶梯改成按天走：熬过一夜 = 挣到一件武器。
func _offer_day_weapon() -> void:
	var want := ""
	for k in wdef.keys():
		var wd: Dictionary = wdef[k]
		var id := String(wd["id"])
		if int(wd.get("unlock_day", 0)) == day_count and not owns(id):
			want = id
			break
	if want == "":
		return
	for _k in range(40):
		var a := rng.randf_range(0.0, TAU)
		var d := rng.randf_range(3.0, 7.0)
		var p := Vector2(player["x"], player["y"]) + Vector2(cos(a), sin(a)) * d
		if _walkable(int(floor(p.x)), int(floor(p.y))):
			pickups.append({"x": p.x, "y": p.y, "kind": "wep",
				"wep": want, "t": 0.0, "life": 999.0})
			_say("附近有东西", 2.4)
			events.append({"k": "offer", "id": want})
			return


func _kill(z: Dictionary) -> void:
	z["dead"] = true
	z["dead_t"] = 2.2
	kills += 1
	shake = maxf(shake, 0.30)
	_blood(Vector2(z["x"], z["y"]), 22)
	decals.append({"x": z["x"], "y": z["y"], "r": _zrad(z) * 1.5, "life": 999.0})
	events.append({"k": "kill", "id": String(z["id"])})
	# 偶尔掉个弹匣 —— 弹药必须一直是个问题
	if rng.randf() < float(tune["fx"]["ammo_drop"]):
		_drop(Vector2(z["x"], z["y"]), "ammo")


# ══════════════════════════════════════════════════════════
#  丧尸
# ══════════════════════════════════════════════════════════

func _tick_zombies(d: float) -> void:
	var pr := float(tune["player"]["radius"])
	for zz in zombies:
		var z: Dictionary = zz
		if z["dead"]:
			z["dead_t"] = float(z["dead_t"]) - d
			continue

		var zi: Dictionary = zdef[String(z["id"])]
		var r := _zrad(z)
		var spd := float(zi["speed"]) * float(z.get("spd_mult", 1.0))

		var to_p := Vector2(player["x"], player["y"]) - Vector2(z["x"], z["y"])
		var dist := to_p.length()

		# 感知不必每帧问一次。隔 0.15 秒看一眼，反应上毫无区别，
		# 但三十只丧尸一齐问，就是三十条视线射线每帧重算一遍。
		z["see_t"] = float(z["see_t"]) - d
		var see := false
		if float(z["see_t"]) <= 0.0:
			z["see_t"] = 0.15
			see = dist < float(zi["see"]) and _los(z["x"], z["y"], player["x"], player["y"])
			z["see"] = see
		else:
			see = bool(z["see"])

		if see:
			z["alert"] = float(tune["zombie"]["alert_time"])
			z["lx"] = player["x"]
			z["ly"] = player["y"]
		elif float(z["alert"]) > 0.0:
			z["alert"] = maxf(0.0, float(z["alert"]) - d)

		var vel := Vector2.ZERO
		var st := String(z["state"])

		if st == "idle":
			z["wt"] = float(z["wt"]) - d
			if float(z["wt"]) <= 0.0:
				z["wt"] = rng.randf_range(1.4, 3.8)
				z["wa"] = rng.randf_range(-PI, PI)
			vel = Vector2(cos(float(z["wa"])), sin(float(z["wa"]))) * spd * 0.34
			z["face"] = lerp_angle(float(z["face"]), float(z["wa"]), minf(1.0, d * 3.0))
			if float(z["alert"]) > 0.0:
				z["state"] = "hunt"
			z["atk_cd"] = maxf(0.0, float(z["atk_cd"]) - d)

		elif st == "hunt":
			z["atk_cd"] = maxf(0.0, float(z["atk_cd"]) - d)
			# 警觉过期不等于放弃。刷怪点本来就在视线外，
			# 要是靠「看见你」才动身，全场丧尸会集体在原地打转，
			# 这一波永远打不完。远处的一直顺着流场摸过来；
			# 只有已经贴到跟前还看不见，才真的当你是死了。
			if float(z["alert"]) <= 0.0 and dist < 6.0:
				z["state"] = "idle"
				z["wt"] = 0.5
			else:
				var tgt := Vector2(z["lx"], z["ly"])
				var pos := Vector2(z["x"], z["y"])
				var dv := Vector2.ZERO
				if see:
					dv = tgt - pos
				else:
					dv = _flow_dir(pos)
				if dv.length() > 0.01:
					dv = dv.normalized()
					# 前面有工事就啃它，别傻站着撞
					var ahead := pos + dv * (r + 0.34)
					var agx := int(floor(ahead.x))
					var agy := int(floor(ahead.y))
					if agx >= 0 and agy >= 0 and agx < map_w and agy < map_h \
							and build_grid[agy * map_w + agx] != 0:
						_hit_building(z, agx, agy)
						vel = Vector2.ZERO
					else:
						vel = dv * spd
						z["face"] = lerp_angle(float(z["face"]), dv.angle(), minf(1.0, d * 7.0))
				if see and dist < r + pr + 0.42 and float(z["atk_cd"]) <= 0.0:
					z["state"] = "wind"
					z["wt"] = float(tune["zombie"]["windup"])
					z["wx"] = z["x"]
					z["wy"] = z["y"]
					events.append({"k": "wind", "at": Vector2(z["x"], z["y"])})

		elif st == "wind":
			# 起手那一下停住不动 —— 给玩家躲开的机会，这是全部的公平性来源
			z["wt"] = float(z["wt"]) - d
			var fa := float(z["face"])
			vel = Vector2(-cos(fa), -sin(fa)) * spd * 0.12
			if float(z["wt"]) <= 0.0:
				z["state"] = "hunt"
				z["atk_cd"] = float(zi["atk_cd"])
				# 用「起手时的位置」判定，躲开就真的躲开了
				var moved := Vector2(z["x"], z["y"]).distance_to(Vector2(z["wx"], z["wy"]))
				var now := Vector2(z["x"], z["y"]).distance_to(Vector2(player["x"], player["y"]))
				if moved < float(tune["zombie"]["hurt_range"]) and now < r + pr + 0.75:
					_hit_player(float(zi["dmg"]) * float(z.get("dmg_mult", 1.0)), z)

		# 击退
		var kx := float(z["kx"])
		var ky := float(z["ky"])
		if absf(kx) > 0.01 or absf(ky) > 0.01:
			vel += Vector2(kx, ky)
			z["kx"] = kx * maxf(0.0, 1.0 - d * 9.0)
			z["ky"] = ky * maxf(0.0, 1.0 - d * 9.0)

		if vel.length() > 0.001:
			_move_axis(z, Vector2(z["x"], z["y"]) + vel * d, r)

		z["hit_t"] = maxf(0.0, float(z["hit_t"]) - d)
		z["anim"] = float(z["anim"]) + d * (1.0 + spd * 0.35)


## 别叠成一坨。O(n²)，但场上最多 30 来只，不值当优化。
func _separate() -> void:
	var n := zombies.size()
	for i in range(n):
		var a: Dictionary = zombies[i]
		if a["dead"]:
			continue
		var ar := _zrad(a)
		for j in range(i + 1, n):
			var b: Dictionary = zombies[j]
			if b["dead"]:
				continue
			var br := _zrad(b)
			var dv := Vector2(b["x"], b["y"]) - Vector2(a["x"], a["y"])
			var want := ar + br + 0.08
			var l := dv.length()
			if l >= want:
				continue
			if l < 0.0001:
				dv = Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
				l = 0.001
			var push := dv / l * (want - l) * 0.5
			_move_axis(a, Vector2(a["x"], a["y"]) - push, ar)
			_move_axis(b, Vector2(b["x"], b["y"]) + push, br)


func _hit_player(dmg: float, z: Dictionary) -> void:
	player["hp"] = maxf(0.0, float(player["hp"]) - dmg)
	player["hurt_t"] = 0.38
	shake = maxf(shake, 0.75)
	events.append({"k": "hurt", "from": Vector2(z["x"], z["y"])})
	# 被咬着的时候把人推开一点，不然站着不动就是死
	var away := (Vector2(player["x"], player["y"]) - Vector2(z["x"], z["y"]))
	if away.length() > 0.001:
		away = away.normalized()
		_move_axis(player, Vector2(player["x"], player["y"]) + away * 0.45, float(tune["player"]["radius"]))
	if float(player["hp"]) <= 0.0:
		over = true
		events.append({"k": "over"})


# ══════════════════════════════════════════════════════════
#  昼夜
#
#  原来那套是「波次 / 喘息」两段式：打一批，歇一会儿，再打一批。
#  现在换成一天一个循环：
#
#      白天  → 捡料、建造
#      黄昏  → 备战，场上还没捡的料全部作废
#      夜里  → 尸潮不断往营地里涌
#      黎明  → 晨光把还活着的全烧掉
#      天亮  → 进入下一天，补给落地，新武器扔到营地附近
#
#  「天亮清场」是整个循环的关键：它把「这一夜没打完怎么办」
#  变成一个不需要答案的问题 —— 撑到天亮就算你赢。
# ══════════════════════════════════════════════════════════

func _tick_cycle(d: float) -> void:
	phase_t += d
	match day_phase:
		"day":
			_tick_resources(d)
			_topup_resources(d)
			# night_enabled = false 时白天不会结束 —— 开发白天的沙盒模式。
			# 切回夜晚只要把 tune.json 里那个开关打开。
			if bool(tune["cycle"].get("night_enabled", true)) and phase_t >= phase_len:
				_enter_phase("dusk")
		"dusk":
			if phase_t >= phase_len:
				_enter_phase("night")
		"night":
			_tick_night(d)
			if phase_t >= phase_len:
				_enter_phase("dawn")
		"dawn":
			if phase_t >= phase_len:
				_enter_phase("day")


func _enter_phase(p: String) -> void:
	day_phase = p
	phase_t = 0.0
	var c: Dictionary = tune["cycle"]
	match p:
		"day":
			phase_len = float(c["day_len"])
			day_count += 1
			_say("天亮了 · 第 %d 天" % day_count, 3.2)
			events.append({"k": "dawn", "n": day_count})
			# 天亮补给 + 新武器。武器扔到营地附近，得自己走过去捡。
			_drop_supplies(int(tune["waves"]["supplies"]))
			_offer_day_weapon()
			_spawn_resource_nodes()
		"dusk":
			phase_len = float(c["dusk_len"])
			# 黄昏一到，没捡的料全部作废 —— 逼你白天别磨蹭
			res_nodes.clear()
			_say("天黑了" if night_index == 0 else "第 %d 夜" % (night_index + 1), 3.2)
			events.append({"k": "dusk", "n": night_index + 1})
		"night":
			phase_len = float(c["night_len"])
			night_index += 1
			night_spawn_t = 0.6
			_say("第 %d 夜" % night_index, 3.2)
			events.append({"k": "night", "n": night_index})
		"dawn":
			phase_len = float(c["dawn_len"])
			_burn_zombies()
			events.append({"k": "burn", "n": burned})


## 晨光。烧掉的不算击杀，也不掉东西 —— 它们是被太阳晒没的。
func _burn_zombies() -> void:
	var n := 0
	for zz in zombies:
		var z: Dictionary = zz
		if z["dead"]:
			continue
		z["dead"] = true
		z["dead_t"] = 1.6
		n += 1
	burned += n


## 夜里的出怪节奏：越到后半夜越密。场上数量有上限，不是无限刷。
func _tick_night(d: float) -> void:
	var c: Dictionary = tune["cycle"]
	var prog := clampf(phase_t / maxf(1.0, phase_len), 0.0, 1.0)
	var gap := lerpf(float(c["night_spawn_gap"]), float(c["night_spawn_gap_min"]), prog)
	var cap := int(c["night_alive_cap"])
	night_spawn_t -= d
	if night_spawn_t <= 0.0 and _alive_count() < cap:
		night_spawn_t = gap
		_try_spawn()


## 夜里的丧尸比白天凶一点 —— 但只加速，不加血不加伤。
## 白天根本没有丧尸，所以这个倍率只在夜里生效。
func _night_mods() -> Array[float]:
	var c: Dictionary = tune["cycle"]
	return [float(c["night_speed_mult"]), float(c["night_hp_mult"]), float(c["night_dmg_mult"])]


func _alive_count() -> int:
	var n := 0
	for zz in zombies:
		if not zz["dead"]:
			n += 1
	return n


## 生在远处 —— 不从你脸上冒出来。
##
## 村子是开阔地，「视线外」的位置不多。所以规矩分两段：
##   · 近处（16 格内）：一律不刷
##   · 16~22 格：必须在视线外
##   · 22 格开外：随它去 —— 丧尸从田埂上走过来你看得见，那不叫吓人，那叫预告
## 要是六十次都没找到合格位置，就退而求其次用最远那个，
## 绝不能「刷不出来」—— 那会让这一波永远打不完。
func _try_spawn() -> bool:
	var far := float(tune["waves"]["min_spawn_dist"])
	var me := Vector2(player["x"], player["y"])
	var best_p := Vector2.INF
	var best_d := 0.0
	for _k in range(60):
		var gx := rng.randi_range(1, map_w - 2)
		var gy := rng.randi_range(1, map_h - 2)
		if not _walkable(gx, gy):
			continue
		var p := Vector2(gx + 0.5, gy + 0.5)
		var d := p.distance_to(me)
		if d > best_d:
			best_d = d
			best_p = p
		if d < far:
			continue
		if d < far + 6.0 and _los(me.x, me.y, p.x, p.y):
			continue
		_spawn_z(p, _pick_type(_spawn_level()))
		return true
	# 兜底：把最远的那个用上
	if best_d >= far and best_p != Vector2.INF:
		_spawn_z(best_p, _pick_type(_spawn_level()))
		return true
	return false


## 夜里的强度按「第几夜」算，白天理论上不会有丧尸（天亮时全烧了）。
func _spawn_level() -> int:
	return maxi(1, night_index)


func _pick_type(w: int) -> String:
	var ids: Array[String] = []
	var ws: Array[float] = []
	for k in zdef.keys():
		var dd: Dictionary = zdef[k]
		if w < int(dd["from_night"]):
			continue
		var weight := float(dd["weight"])
		if w > int(dd["from_night"]):
			weight += float(dd.get("ramp", 0.0)) * float(w - int(dd["from_night"]))
		if weight <= 0.0:
			continue
		ids.append(String(k))
		ws.append(weight)
	if ids.is_empty():
		return "walker"
	var total := 0.0
	for x in ws:
		total += x
	var r := rng.randf() * total
	for i in range(ids.size()):
		r -= ws[i]
		if r <= 0.0:
			return ids[i]
	return ids[ids.size() - 1]


func _spawn_z(p: Vector2, type_id: String) -> void:
	var zi: Dictionary = zdef[type_id]
	var mods := _night_mods()
	var hp_mult := mods[1]
	var dmg_mult := mods[2]
	if day_phase != "night":
		hp_mult = 1.0
		dmg_mult = 1.0
	zombies.append({
		"uid": _uid, "id": type_id,
		"x": p.x, "y": p.y,
		"hp": float(zi["hp"]) * hp_mult, "hp_max": float(zi["hp"]) * hp_mult,
		"scale": float(zi["scale"]),
		"spd_mult": mods[0] if day_phase == "night" else 1.0,
		"dmg_mult": dmg_mult,
		"state": "hunt", "face": rng.randf_range(-PI, PI),
		"wa": rng.randf_range(-PI, PI), "wt": rng.randf_range(0.5, 3.0),
		"alert": float(tune["zombie"]["alert_time"]),
		"lx": player["x"], "ly": player["y"],
		"atk_cd": rng.randf_range(0.0, 0.8),
		"kx": 0.0, "ky": 0.0, "hit_t": 0.0, "anim": rng.randf() * 6.0,
		"see": true, "see_t": rng.randf_range(0.0, 0.15),
		"dead": false, "dead_t": 0.0,
	})
	_uid += 1


func _reap() -> void:
	for i in range(zombies.size() - 1, -1, -1):
		if zombies[i]["dead"] and float(zombies[i]["dead_t"]) <= 0.0:
			zombies.remove_at(i)


# ══════════════════════════════════════════════════════════
#  补给
# ══════════════════════════════════════════════════════════

func _drop_supplies(n: int) -> void:
	for _i in range(n):
		for _k in range(40):
			var a := rng.randf_range(0.0, TAU)
			var d := rng.randf_range(2.5, 7.0)
			var p := Vector2(player["x"], player["y"]) + Vector2(cos(a), sin(a)) * d
			if _walkable(int(floor(p.x)), int(floor(p.y))):
				var low := float(player["hp"]) < float(player["hp_max"]) * 0.55
				var kind := "ammo"
				if rng.randf() < (float(tune["waves"]["med_chance_low"]) if low else 0.42):
					kind = "med"
				_drop(p, kind)
				break


func _drop(p: Vector2, kind: String) -> void:
	pickups.append({"x": p.x, "y": p.y, "kind": kind, "t": 0.0, "life": 40.0})


func _tick_pickups(d: float) -> void:
	var w: Dictionary = tune["waves"]
	for i in range(pickups.size() - 1, -1, -1):
		var pk: Dictionary = pickups[i]
		pk["t"] = float(pk["t"]) + d
		pk["life"] = float(pk["life"]) - d
		var p := Vector2(pk["x"], pk["y"])
		if p.distance_to(Vector2(player["x"], player["y"])) < 0.95:
			var kind := String(pk["kind"])
			if kind == "med":
				player["hp"] = minf(float(player["hp_max"]), float(player["hp"]) + float(w["med_heal"]))
				events.append({"k": "pickup", "kind": "med"})
			elif kind == "wep":
				_switch_weapon(String(pk["wep"]))
				events.append({"k": "pickup", "kind": "wep"})
			elif String(_wep()["kind"]) == "ranged":
				var gw := _wep()
				player["mag"] = int(gw["mag_max"])
				player["reserve"] = mini(int(gw["reserve_max"]), int(player["reserve"]) + int(w["ammo_give"]))
				events.append({"k": "pickup", "kind": "ammo"})
			else:
				# 拿着刀的时候捡到弹药箱，没处使 —— 总不能让人捡起一箱子弹攥在手里
				player["hp"] = minf(float(player["hp_max"]), float(player["hp"]) + 10.0)
				events.append({"k": "pickup", "kind": "junk"})
			pickups.remove_at(i)
			continue
		if float(pk["life"]) <= 0.0:
			pickups.remove_at(i)


# ══════════════════════════════════════════════════════════
#  营地与建造
#
#  「建造」不做自由摆放 —— 那会撞穿三条地形铁律
#  （空地能走 / 流场寻路 / 刷怪规则），规模也差一个量级。
#  改做**固定工事位**：营地周围一圈标好的空地，按键就能建。
#
#  四种工事各有各的用处，不是换皮：
#    尖桩  挡路，撞上去掉血，但脆
#    路障  挡路 + 挡视线，结实
#    陷坑  不挡路，踩上去重伤，一次一只
#    火盆  不挡路，唯一第二种光
#
#  丧尸会啃工事 —— 墙破了位子就空出来，可以重建。
#  所以「守」是真的守，不是摆个模型。
# ══════════════════════════════════════════════════════════

## 营地 = 开局站的地方。工事围着你建。
func _camp() -> Vector2:
	return camp


## 能不能在这儿建：得在营地范围内、得是可走的空地、上面不能已经有东西
func can_place(gx: int, gy: int) -> bool:
	return _can_place_base(gx, gy)


## 分位置判定。want_indoor = true 要屋里，false 要屋外。
## 一件工事只在它该待的地方能建 —— 门闩进不了院子，尖桩也进不了屋。
func can_place_in(gx: int, gy: int, want_indoor: bool) -> bool:
	if not _can_place_base(gx, gy):
		return false
	return is_indoor(gx, gy) == want_indoor


## 这一格在屋里吗
func is_indoor(gx: int, gy: int) -> bool:
	if gx < 0 or gy < 0 or gx >= map_w or gy >= map_h:
		return false
	return indoor[gy * map_w + gx] == 1


## 这一格是门洞吗
func is_door(gx: int, gy: int) -> bool:
	if gx < 0 or gy < 0 or gx >= map_w or gy >= map_h:
		return false
	return door_cells.has(gy * map_w + gx)


func _can_place_base(gx: int, gy: int) -> bool:
	if not _walkable(gx, gy):
		return false
	if gx < 1 or gy < 1 or gx >= map_w - 1 or gy >= map_h - 1:
		return false
	if build_grid[gy * map_w + gx] != 0:
		return false
	for b in buildings:
		var bd: Dictionary = b
		if int(bd["x"]) == gx and int(bd["y"]) == gy:
			return false
	for s in sites:
		var sd: Dictionary = s
		if int(sd["x"]) == gx and int(sd["y"]) == gy:
			return false
	# 建造范围已经取消（build.radius = 999）—— 房子有 100 平，
	# 围着营地画一个 4.5 格的圈根本圈不住自己的家。
	# 只留一条硬规矩：**不能建在玩家正踩的那一格**，
	# 否则玩家会被自己的工事卡在原地出不来。
	var px := int(floor(float(player["x"])))
	var py := int(floor(float(player["y"])))
	if gx == px and gy == py:
		return false
	return true


## 站在草铺上喘气快一点（末日里能歇着是奢侈）
func _bed_mult() -> float:
	var gx := int(floor(float(player["x"])))
	var gy := int(floor(float(player["y"])))
	for b in buildings:
		var bd: Dictionary = b
		if String(bd["id"]) != "bedroll":
			continue
		if int(bd["x"]) == gx and int(bd["y"]) == gy:
			return float(bdef["bedroll"].get("stamina_mult", 1.0))
	return 1.0


## 这一格离哪道门近不近（chebyshev 距离 <= r 就算近）。
## 道具不能堵在人家门口 —— 门就一格宽，堵死了那间屋就废了。
func _near_door(gx: int, gy: int, r: int) -> bool:
	for i in range(house_doors.size()):
		var dp: Vector2i = house_doors[i]
		if absi(dp.x - gx) <= r and absi(dp.y - gy) <= r:
			return true
		if i < door_out.size():
			var op: Vector2i = door_out[i]
			if absi(op.x - gx) <= r and absi(op.y - gy) <= r:
				return true
	return false


## 离玩家最近的、某一种障碍的格子（-1 = 没有）。调试和机器人都用得上。
func nearest_of(kind: int) -> Vector2i:
	var me := player_pos()
	var best := Vector2i(-1, -1)
	var bd := 1e20
	for gy in range(1, map_h - 1):
		for gx in range(1, map_w - 1):
			var idx := gy * map_w + gx
			if grid[idx] != 1 or obs_kind[idx] != kind:
				continue
			var d := Vector2(float(gx) + 0.5, float(gy) + 0.5).distance_to(me)
			if d < bd:
				bd = d
				best = Vector2i(gx, gy)
	return best


## 能不能建：钱够不够
func can_build(build_id: String) -> bool:
	if not bdef.has(build_id):
		return false
	var bd: Dictionary = bdef[build_id]
	return int(res_stocks.get("wood", 0)) >= int(bd.get("wood", 0)) \
		and int(res_stocks.get("scrap", 0)) >= int(bd.get("scrap", 0)) \
		and int(res_stocks.get("parts", 0)) >= int(bd.get("parts", 0))


## 放下一件工事。
##
## 注意：**不是放下就成**。放下只是「起了个工」，得有人在旁边守着，
## 进度条才会走。守墙的时间就是你出门找料的时间，两者互相挤占 ——
## 这是白天唯一有取舍的地方，不然白天就退化成捡垃圾。
##
## 同时只能有一个工地。你不能同时开三个工然后去跑图。
func build_at(gx: int, gy: int, build_id: String) -> bool:
	if not bdef.has(build_id):
		return false
	var bd: Dictionary = bdef[build_id]
	# 位置对不对：这件工事该建在屋里还是屋外？
	var want_in := String(bd.get("place", "out")) == "in"
	if not can_place_in(gx, gy, want_in):
		events.append({"k": "wrongplace", "id": build_id, "in": want_in})
		return false
	# 门闩、铁闸门只能闩在门框上
	if (build_id == "doorbar" or build_id == "irongate") and not is_door(gx, gy):
		events.append({"k": "wrongplace", "id": build_id, "in": true})
		return false
	if not sites.is_empty():
		events.append({"k": "busy"})
		return false
	if not can_build(build_id):
		events.append({"k": "nores"})
		return false

	var wood := int(bd.get("wood", 0))
	var scrap := int(bd.get("scrap", 0))
	var parts := int(bd.get("parts", 0))
	res_stocks["wood"] = int(res_stocks.get("wood", 0)) - wood
	res_stocks["scrap"] = int(res_stocks.get("scrap", 0)) - scrap
	res_stocks["parts"] = int(res_stocks.get("parts", 0)) - parts

	var bt := float(bd.get("build_time", 5.0))
	sites.append({
		"id": build_id, "x": gx, "y": gy,
		"t": 0.0, "build_time": bt,
		"rot": rng.randf_range(0.0, TAU),
	})
	events.append({"k": "site", "id": build_id, "x": gx, "y": gy, "time": bt})
	return true


## 采集：伐木 / 拆废料 / 搜屋。
##
## 和施工共用一套「工地」机制 —— 点目标、起个活、得在旁边守着、进度走完出货。
## 区别只有两处：
##   · **不扣料**（用木头换木头是死循环），改为**出货**
##   · **采完地形会变**：树倒了、废料堆拆了、屋子被翻过了
func scavenge_at(gx: int, gy: int, kind: String) -> bool:
	if not gather_def.has(kind):
		return false
	if not sites.is_empty():
		events.append({"k": "busy"})
		return false
	var gd: Dictionary = gather_def[kind]
	if not _gather_target_ok(gx, gy, String(gd.get("target", ""))):
		events.append({"k": "wrongplace", "id": kind, "in": false})
		return false
	var bt := float(gd.get("time", 6.0))
	sites.append({
		"id": kind, "x": gx, "y": gy,
		"t": 0.0, "build_time": bt,
		"rot": 0.0, "mode": "gather",
	})
	events.append({"k": "site", "id": kind, "x": gx, "y": gy, "time": bt})
	return true


## 这个格子能不能当这个采集动作的目标（main.gd 画高亮时用）
func can_gather_at(gx: int, gy: int, kind: String) -> bool:
	if not gather_def.has(kind):
		return false
	return _gather_target_ok(gx, gy, String(gather_def[kind].get("target", "")))


## 这一格能不能当采集目标
func _gather_target_ok(gx: int, gy: int, target: String) -> bool:
	if gx < 1 or gy < 1 or gx >= map_w - 1 or gy >= map_h - 1:
		return false
	var idx := gy * map_w + gx
	match target:
		"tree":
			return grid[idx] == 1 and obs_kind[idx] == OK_TREE
		"scrap":
			return grid[idx] == 1 and obs_kind[idx] == OK_SCRAP
		"house":
			# 搜屋：得在屋里，而且这间屋子还没翻过
			if indoor[idx] != 1:
				return false
			var hi := _house_index_at(gx, gy)
			if hi < 0:
				return false
			if int(house_looted.get(hi, 0)) > 0:
				return false
			# 而且你得真的在这间屋里 —— 「进屋翻箱倒柜」不是站在外面点一下
			var ph := _house_index_at(int(floor(float(player["x"]))), int(floor(float(player["y"]))))
			return ph == hi
	return false


## 这一格属于第几栋房子（-1 = 不属于任何房子）
func _house_index_at(gx: int, gy: int) -> int:
	for i in range(houses.size()):
		var r: Rect2i = houses[i]
		if gx >= r.position.x and gx < r.position.x + r.size.x \
				and gy >= r.position.y and gy < r.position.y + r.size.y:
			return i
	return -1


## 这间屋子里有没有工具箱（有的话搜屋能多翻出一份零件）
func _house_has_toolbox(hi: int) -> bool:
	if hi < 0 or hi >= houses.size():
		return false
	var r: Rect2i = houses[hi]
	for b in buildings:
		var bd: Dictionary = b
		if String(bd["id"]) != "toolbox":
			continue
		var bx := int(bd["x"])
		var by := int(bd["y"])
		if bx >= r.position.x and bx < r.position.x + r.size.x \
				and by >= r.position.y and by < r.position.y + r.size.y:
			return true
	return false


## 采集完成 → 出货，并且地形变了
func _finish_gather(s: Dictionary) -> void:
	var kind := String(s["id"])
	var gx := int(s["x"])
	var gy := int(s["y"])
	sites.clear()
	var gd: Dictionary = gather_def.get(kind, {})
	var yk := String(gd.get("yield_kind", "wood"))
	var amt := int(gd.get("yield_amount", 1))
	var idx := gy * map_w + gx
	if kind == "loot":
		var hi := _house_index_at(gx, gy)
		if hi >= 0:
			if _house_has_toolbox(hi):
				amt *= 2
			house_looted[hi] = int(house_looted.get(hi, 0)) + 1
	elif kind == "chop":
		if grid[idx] == 1 and obs_kind[idx] == OK_TREE:
			grid[idx] = 0          # 树倒了 —— 那格能走了
			obs_kind[idx] = OK_TREE
	elif kind == "salvage":
		if grid[idx] == 1 and obs_kind[idx] == OK_SCRAP:
			grid[idx] = 0          # 废铁拆完了
			obs_kind[idx] = OK_TREE
	_gain(yk, amt, gx, gy)
	events.append({"k": "gather", "id": kind, "x": gx, "y": gy, "res": yk, "n": amt})


## 装进背包。装不下的**掉在地上** —— 跟捡料一个规矩，料不会凭空消失。
func _gain(kind: String, amt: int, gx: int, gy: int) -> int:
	var cap := carry_cap(kind)
	var have := int(res_stocks.get(kind, 0))
	var room := maxi(0, cap - have)
	var take := mini(room, amt)
	res_stocks[kind] = have + take
	var drop := amt - take
	if drop > 0:
		_drop_resource(gx, gy, kind, drop)
		events.append({"k": "full", "kind": kind})
	return take


## 在地上丢一个料堆
func _drop_resource(gx: int, gy: int, kind: String, amt: int) -> void:
	res_nodes.append({"x": float(gx) + 0.5, "y": float(gy) + 0.5,
		"kind": kind, "amount": amt, "t": 0.0})


## 工地推进。**人得在旁边** —— 走远了就停工（暂停，不倒退）。
func _tick_sites(d: float) -> void:
	if sites.is_empty():
		return
	var s: Dictionary = sites[0]
	var p := Vector2(float(s["x"]) + 0.5, float(s["y"]) + 0.5)
	var me := Vector2(player["x"], player["y"])
	var near := me.distance_to(p) <= float(tune["build"].get("build_radius", 3.2))
	s["near"] = near
	if not near:
		return
	s["t"] = float(s["t"]) + d
	if float(s["t"]) >= float(s["build_time"]):
		_finish_site(s)


## 工地完工 → 变成真正的工事
func _finish_site(s: Dictionary) -> void:
	if String(s.get("mode", "build")) == "gather":
		_finish_gather(s)
		return
	var build_id := String(s["id"])
	var gx := int(s["x"])
	var gy := int(s["y"])
	sites.clear()
	var bd: Dictionary = bdef[build_id]
	var b := {
		"id": build_id, "x": gx, "y": gy,
		"hp": float(bd.get("hp", 0.0)), "hp_max": float(bd.get("hp", 0.0)),
		"atk_cd": 0.0, "cd": 0.0, "t": 0.0, "rot": float(s.get("rot", 0.0)),
	}
	buildings.append(b)
	built_done += 1
	# 陷坑、火盆、储物架、弩台不挡路；路障挡视线；尖桩只挡路
	if build_id == "barricade":
		build_grid[gy * map_w + gx] = 1
	elif build_id == "spike":
		build_grid[gy * map_w + gx] = 2
	elif build_id == "doorbar" or build_id == "irongate":
		# 门闩 / 铁闸门把门洞彻底堵死 —— 丧尸进不来，你也出不去了。
		build_grid[gy * map_w + gx] = 1
		grid[gy * map_w + gx] = 1
		obs_kind[gy * map_w + gx] = OK_BUILDING
	events.append({"k": "build", "id": build_id, "x": gx, "y": gy})


## 取消施工。退一半料 —— 干了一半不干了，还是得亏。
## 采集的活儿没花料，取消不退东西。
func cancel_site(gx: int, gy: int) -> bool:
	for i in range(sites.size() - 1, -1, -1):
		var s: Dictionary = sites[i]
		if int(s["x"]) != gx or int(s["y"]) != gy:
			continue
		if String(s.get("mode", "build")) != "gather":
			var bd: Dictionary = bdef[String(s["id"])]
			var rf := float(tune["build"]["refund"])
			res_stocks["wood"] = int(res_stocks.get("wood", 0)) + int(float(bd.get("wood", 0)) * rf)
			res_stocks["scrap"] = int(res_stocks.get("scrap", 0)) + int(float(bd.get("scrap", 0)) * rf)
			res_stocks["parts"] = int(res_stocks.get("parts", 0)) + int(float(bd.get("parts", 0)) * rf)
		sites.remove_at(i)
		events.append({"k": "unbuild", "id": String(s["id"]), "x": gx, "y": gy})
		return true
	return false


## 拆掉。返一半料 —— 拆错位置要疼，但不至于血本无归。
## 工地也能拆（等于取消施工）。
func remove_at(gx: int, gy: int) -> bool:
	for i in range(buildings.size() - 1, -1, -1):
		var b: Dictionary = buildings[i]
		if int(b["x"]) != gx or int(b["y"]) != gy:
			continue
		var bd: Dictionary = bdef[String(b["id"])]
		var rf := float(tune["build"]["refund"])
		res_stocks["wood"] = int(res_stocks.get("wood", 0)) + int(float(bd.get("wood", 0)) * rf)
		res_stocks["scrap"] = int(res_stocks.get("scrap", 0)) + int(float(bd.get("scrap", 0)) * rf)
		res_stocks["parts"] = int(res_stocks.get("parts", 0)) + int(float(bd.get("parts", 0)) * rf)
		build_grid[gy * map_w + gx] = 0
		if String(b["id"]) == "doorbar" or String(b["id"]) == "irongate":
			# 拆了门闩，门洞重新通开
			grid[gy * map_w + gx] = 0
			obs_kind[gy * map_w + gx] = OK_TREE
		buildings.remove_at(i)
		events.append({"k": "unbuild", "id": String(b["id"]), "x": gx, "y": gy})
		return true
	return cancel_site(gx, gy)


## 丧尸啃工事。啃掉了就拆，位子空出来可以重建。
func _hit_building(z: Dictionary, gx: int, gy: int) -> void:
	for i in range(buildings.size() - 1, -1, -1):
		var b: Dictionary = buildings[i]
		if int(b["x"]) != gx or int(b["y"]) != gy:
			continue
		if float(b.get("atk_cd", 0.0)) > 0.0:
			return
		b["atk_cd"] = float(tune["zombie"]["building_atk_cd"])
		var dmg := float(tune["zombie"]["building_dmg"])
		b["hp"] = float(b["hp"]) - dmg
		bld_hits += 1
		events.append({"k": "bhit", "at": Vector2(gx + 0.5, gy + 0.5)})
		if float(b["hp"]) <= 0.0:
			build_grid[gy * map_w + gx] = 0
			if String(b["id"]) == "doorbar" or String(b["id"]) == "irongate":
				# 门闩被撞断了，门洞重新通开
				grid[gy * map_w + gx] = 0
				obs_kind[gy * map_w + gx] = OK_TREE
			buildings.remove_at(i)
			events.append({"k": "bbreak", "id": String(b["id"]), "x": gx, "y": gy})
		return


## 陷坑。踩上去就扎，一次只扎一只，扎完要等冷却。
## 火雷是它的升级版：一次炸一片。
func _tick_traps(d: float) -> void:
	for b in buildings:
		var bd: Dictionary = b
		bd["t"] = float(bd["t"]) + d
		var bid := String(bd["id"])
		if bid != "trap" and bid != "firemine":
			continue
		if float(bd["cd"]) > 0.0:
			bd["cd"] = maxf(0.0, float(bd["cd"]) - d)
			continue
		var spec: Dictionary = bdef[bid]
		var tx := float(bd["x"]) + 0.5
		var ty := float(bd["y"]) + 0.5
		var rr := float(spec.get("radius", 0.85))
		var hit := 0
		for zz in zombies:
			var z: Dictionary = zz
			if z["dead"]:
				continue
			if Vector2(z["x"], z["y"]).distance_to(Vector2(tx, ty)) < rr:
				_damage_z(z, float(spec.get("dmg", 45.0)), false, Vector2(0.0, 1.0), 0.0)
				hit += 1
				if bid == "trap":
					break       # 陷坑一次只扎一只
		if hit > 0:
			bd["cd"] = float(spec.get("cd", 7.0))


## 弩台。自己会射，但每发要烧掉一份废铁 —— 铁既是建材，也是它的箭。
##
## 它守的是**门**：只能打到自家门口那一片。屋里守门，屋外围路，
## 两套防御各管各的，弩台是屋里那一套的牙齿。
func _tick_turrets(d: float) -> void:
	for b in buildings:
		var bd: Dictionary = b
		if String(bd["id"]) != "ballista":
			continue
		if float(bd["cd"]) > 0.0:
			bd["cd"] = maxf(0.0, float(bd["cd"]) - d)
			continue
		var spec: Dictionary = bdef["ballista"]
		var tgt: Dictionary = {}
		var tdist := 1e20
		var mouth := _house_mouth(int(bd["x"]), int(bd["y"]))
		if mouth == Vector2i.ZERO:
			continue
		var mp := Vector2(mouth.x + 0.5, mouth.y + 0.5)
		for zz in zombies:
			var z: Dictionary = zz
			if z["dead"]:
				continue
			var zp := Vector2(z["x"], z["y"])
			var dd := zp.distance_to(mp)
			if dd > float(spec.get("range", 7.0)):
				continue
			if dd < tdist:
				tdist = dd
				tgt = z
		if tgt.is_empty():
			continue
		# 没铁就不射 —— 弹药稀缺这条红线，弩台也得守
		var cost := int(spec.get("scrap_per_shot", 1))
		if int(res_stocks.get("scrap", 0)) < cost:
			continue
		res_stocks["scrap"] = int(res_stocks.get("scrap", 0)) - cost
		var dir := (Vector2(tgt["x"], tgt["y"]) - mp).normalized()
		_damage_z(tgt, float(spec.get("dmg", 38.0)), false, dir, 0.0)
		bd["cd"] = float(spec.get("cd", 2.2))
		events.append({"k": "shot", "at": mp, "dir": dir})


## 这格属于哪栋房子？那栋房子的门在哪儿。找不到就返回 (0,0)。
func _house_mouth(gx: int, gy: int) -> Vector2i:
	for i in range(houses.size()):
		var r: Rect2i = houses[i]
		if r.has_point(Vector2i(gx, gy)):
			if i < house_doors.size():
				return house_doors[i]
			return Vector2i.ZERO
	return Vector2i.ZERO


## 随身能带多少料。基础值 + 每座储物架的加成。
func carry_cap(kind: String) -> int:
	var c: Dictionary = tune["build"].get("carry", {})
	var cap := int(c.get(kind, 99))
	for b in buildings:
		var bd: Dictionary = b
		if String(bd["id"]) != "shelf":
			continue
		cap += int(bdef["shelf"].get("cap_" + kind, 0))
	return cap


# ══════════════════════════════════════════════════════════
#  资源
#
#  白天地上有料堆，走过去就捡。种类两种：木料、废铁。
#  黄昏一到没捡的料全部作废 —— 逼玩家白天别在一个地方磨蹭。
# ══════════════════════════════════════════════════════════

func _spawn_resource_nodes() -> void:
	var c: Dictionary = tune["cycle"]
	res_nodes.clear()
	_spawn_until(int(c["resource_nodes"]))


## 白天地上会慢慢长出新料堆。
## 没有这个的话，白天一旦不会结束，捡完就没得捡了 —— 白天会变成一个空转的阶段。
func _topup_resources(d: float) -> void:
	var c: Dictionary = tune["cycle"]
	res_refresh_t -= d
	if res_refresh_t > 0.0:
		return
	res_refresh_t = float(c.get("resource_refresh", 20.0))
	_spawn_until(int(c["resource_nodes"]))


## 补料。rand_id 是随机的，用来找地方。
func _spawn_until(want: int) -> void:
	var c: Dictionary = tune["cycle"]
	var min_d := float(c["resource_min_camp_dist"])
	var camp_p := _camp()
	for _i in range(want - res_nodes.size()):
		if res_nodes.size() >= want:
			break
		for _k in range(50):
			var gx := rng.randi_range(2, map_w - 3)
			var gy := rng.randi_range(2, map_h - 3)
			if not _walkable(gx, gy):
				continue
			var p := Vector2(gx + 0.5, gy + 0.5)
			if p.distance_to(camp_p) < min_d:
				continue
			# 贴着房子和树的料堆更好找，但别太密
			if rng.randf() > 0.45 and not _near_cover(gx, gy):
				continue
			var kind := "wood" if rng.randf() < float(c["resource_wood_chance"]) else "scrap"
			var amt := rng.randi_range(int(c["resource_amount"][0]), int(c["resource_amount"][1]))
			res_nodes.append({"x": p.x, "y": p.y, "kind": kind, "amount": amt, "t": 0.0})
			res_spawned += 1
			break


func _near_cover(gx: int, gy: int) -> bool:
	for oy in range(-2, 3):
		for ox in range(-2, 3):
			var nx := gx + ox
			var ny := gy + oy
			if nx < 0 or ny < 0 or nx >= map_w or ny >= map_h:
				continue
			if grid[ny * map_w + nx] != 0:
				return true
	return false


## 捡料。走过去就捡，不用按键 —— 手上忙着砍尸的时候也能顺手捡。
##
## **带不下了就留在地上**。随身带的量有上限，储物架能加 ——
## 所以「生存」这一类工事不是摆着好看的，它决定你一天能攒多少东西。
func _tick_resources(d: float) -> void:
	var rngd := float(tune["cycle"]["resource_pickup_range"])
	var me := Vector2(player["x"], player["y"])
	for i in range(res_nodes.size() - 1, -1, -1):
		var n: Dictionary = res_nodes[i]
		n["t"] = float(n["t"]) + d
		if Vector2(n["x"], n["y"]).distance_to(me) < rngd:
			var kind := String(n["kind"])
			if int(res_stocks.get(kind, 0)) >= carry_cap(kind):
				events.append({"k": "full", "kind": kind})
				continue
			res_stocks[kind] = int(res_stocks.get(kind, 0)) + int(n["amount"])
			res_collected += int(n["amount"])
			events.append({"k": "res", "kind": kind, "n": int(n["amount"])})
			res_nodes.remove_at(i)


# ══════════════════════════════════════════════════════════
#  画面用的碎屑（不影响判定）
# ══════════════════════════════════════════════════════════

func _tick_fx(d: float) -> void:
	var lim := int(tune["fx"]["part_max"])
	for i in range(particles.size() - 1, -1, -1):
		var q: Dictionary = particles[i]
		q["t"] = float(q["t"]) - d
		if float(q["t"]) <= 0.0:
			particles.remove_at(i)
			continue
		q["x"] = float(q["x"]) + float(q["vx"]) * d
		q["y"] = float(q["y"]) + float(q["vy"]) * d
		q["vx"] = float(q["vx"]) * 0.90
		q["vy"] = float(q["vy"]) * 0.90

	for i in range(tracers.size() - 1, -1, -1):
		tracers[i]["t"] = float(tracers[i]["t"]) - d
		if float(tracers[i]["t"]) <= 0.0:
			tracers.remove_at(i)

	var dmax := int(tune["fx"]["blood_max"])
	for i in range(decals.size() - 1, -1, -1):
		decals[i]["life"] = float(decals[i]["life"]) - d
		if float(decals[i]["life"]) <= 0.0:
			decals.remove_at(i)
	if particles.size() > lim:
		particles = particles.slice(particles.size() - lim)


func _blood(at: Vector2, n: int) -> void:
	var dmax := int(tune["fx"]["blood_max"])
	for _i in range(n):
		var a := rng.randf_range(0.0, TAU)
		var sp := rng.randf_range(0.6, 3.4)
		particles.append({
			"x": at.x, "y": at.y, "z": rng.randf_range(0.15, 1.0),
			"vx": cos(a) * sp, "vy": sin(a) * sp,
			"t": rng.randf_range(0.25, 0.7), "life": 0.7,
			"col": Color(0.45, 0.05, 0.06), "r": rng.randf_range(0.04, 0.10),
		})
	if decals.size() < dmax:
		decals.append({"x": at.x, "y": at.y, "r": rng.randf_range(0.35, 0.7), "life": 999.0})


func _sparks(at: Vector2, dir: Vector2) -> void:
	for _i in range(4):
		var d2 := dir.rotated(rng.randf_range(-1.1, 1.1)) * rng.randf_range(0.8, 2.6)
		particles.append({
			"x": at.x, "y": at.y, "z": 0.55,
			"vx": d2.x, "vy": d2.y,
			"t": rng.randf_range(0.10, 0.24), "life": 0.24,
			"col": Color(0.85, 0.72, 0.45), "r": rng.randf_range(0.02, 0.05),
		})


# ══════════════════════════════════════════════════════════
#  村庄生成
#
#  原来那套是 BSP 切房间 + 一格宽的走廊 —— 那是**城市**的骨架，
#  乡村不是那个形状。乡村是：一片开阔地，几栋土房零星散着，
#  田块夹在中间，土路串起来，四周一圈树把村子围住。
#
#  最大的好处：**除了房子和树，全村空地都能走**。
#  路不是挖出来的，是画在地上的颜色 —— 寻路那边一行都不用改，
#  流场照样跑。而且丧尸能四面围过来，不像走廊里排队送。
# ══════════════════════════════════════════════════════════

func _gen_map() -> void:
	grid.resize(map_w * map_h)
	grid.fill(0)                  # 先全是能走的空地
	tile_kind.resize(map_w * map_h)
	tile_kind.fill(TK_GRASS)
	obs_kind.resize(map_w * map_h)
	obs_kind.fill(OK_TREE)
	indoor.resize(map_w * map_h)
	indoor.fill(0)                # 默认都在室外
	door_cells.clear()
	house_doors.clear()
	door_out.clear()
	yard_cells.clear()
	houses.clear()
	house_looted.clear()
	rooms = houses        # 老代码还在用 rooms，让它指同一份

	_border_trees()
	_load_custom_houses()
	_place_main_house()
	_place_houses()
	_place_custom_houses()
	_place_scrap_piles()
	_link_lanes()
	_carve_fields()
	_place_groves()
	_scatter_clutter()
	_place_props()


## 村子四周的树。既是边界，也是丧尸刷出来的地方。
func _border_trees() -> void:
	var b := int(tune["village"]["border"])
	for gy in range(map_h):
		for gx in range(map_w):
			var edge := mini(mini(gx, gy), mini(map_w - 1 - gx, map_h - 1 - gy))
			if edge >= b:
				continue
			# 边缘啃得参差不齐，别像切出来的方框
			if edge == b - 1 and rng.randf() < 0.38:
				continue
			grid[gy * map_w + gx] = 1
			obs_kind[gy * map_w + gx] = OK_TREE


## 房子：**有里屋**。外墙一圈，里面空着能走，墙上开一道门。
##
## 里屋是「室内建造」的地基 —— 门闩、储物架、弩台只能建在里面。
## 外面那些空地是「室外建造」的地基 —— 尖桩、路障、陷坑、火盆只能建在外头。
##
## 两种位置是分开的，不是同一批工事标两个价：
## 屋里安全但地方小，屋外地方大但四面都漏。
func _place_houses() -> void:
	var want := int(tune["village"]["houses"])
	var wr: Array = tune["village"].get("house_w", [9, 12])
	var hr: Array = tune["village"].get("house_h", [7, 9])
	var gap := int(tune["village"].get("house_gap", 5))
	var tries := 0
	while houses.size() < want and tries < 900:
		tries += 1
		var w := rng.randi_range(int(wr[0]), int(wr[1]))
		var h := rng.randi_range(int(hr[0]), int(hr[1]))
		var x := rng.randi_range(2, map_w - w - 3)
		var y := rng.randi_range(2, map_h - h - 3)
		var r := Rect2i(x, y, w, h)
		if _clash(r, gap):
			continue
		houses.append(r)
		_carve_house(r, false)


## 营地旁边那栋大屋 —— 室内建造的据点。
## 优先 7×7（里屋 5×5，摆得开），放不下就退 7×5（里屋 5×3）。
## 营地圈（4.5 格）得盖住它，否则「室内」这一档就没地方用了。
func _place_main_house() -> void:
	var cx := map_w / 2
	var cy := map_h / 2
	# 自定义的房子里标了 "main": true 的，就把它当自己的家
	for ch in custom_houses:
		if not bool(ch.get("main", false)):
			continue
		var cs := _custom_cells(ch)
		var cw := cs.x
		var chh := cs.y
		if cw < 5 or chh < 5:
			continue
		for k in range(40):
			var ang := float(k) * TAU / 16.0
			var rad := 2.0 + float(k % 5)
			var mx := int(cx + cos(ang) * rad) - cw / 2
			var my := int(cy + sin(ang) * rad) - chh / 2
			if mx < 2 or my < 2 or mx + cw >= map_w - 2 or my + chh >= map_h - 2:
				continue
			var mr := Rect2i(mx, my, cw, chh)
			if _clash(mr, 2):
				continue
			houses.append(mr)
			_carve_custom(mr, ch)
			main_house = mr
			return
	var w := int(tune["village"].get("main_w", 13))
	var h := int(tune["village"].get("main_h", 11))
	# 先按 tune 要的尺寸摆；实在塞不进村子，才一档一档缩水。
	for hh in [h, h - 2, h - 4]:
		if hh < 5:
			continue
		if _try_main_house(cx, cy, w, int(hh)):
			return
	for ww in [w - 2, w - 4]:
		if ww < 7:
			continue
		if _try_main_house(cx, cy, int(ww), h):
			return


## 试着在营地旁摆一栋 w×h 的主屋。摆不下就返回 false，不留半成品。
func _try_main_house(cx: int, cy: int, w: int, h: int) -> bool:
	for k in range(40):
		var ang := float(k) * TAU / 16.0
		var rad := 2.0 + float(k % 5)
		var x := int(cx + cos(ang) * rad) - w / 2
		var y := int(cy + sin(ang) * rad) - h / 2
		if x < 2 or y < 2 or x + w >= map_w - 2 or y + h >= map_h - 2:
			continue
		var r := Rect2i(x, y, w, h)
		if _clash(r, 2):
			continue
		# 别压在路上
		var bad := false
		for gy in range(y - 1, y + h + 1):
			for gx in range(x - 1, x + w + 1):
				if gx < 0 or gy < 0 or gx >= map_w or gy >= map_h:
					continue
				if tile_kind[gy * map_w + gx] == TK_PATH:
					bad = true
					break
			if bad:
				break
		if bad:
			continue
		houses.append(r)
		_carve_house(r, true)
		main_house = r
		return true
	return false


## 挖一栋房子：外框是墙（挡路），里面是能走的里屋，墙上开一道门。
func _carve_house(r: Rect2i, is_main: bool) -> void:
	var x := r.position.x
	var y := r.position.y
	var w := r.size.x
	var h := r.size.y
	for gy in range(y, y + h):
		for gx in range(x, x + w):
			var idx := gy * map_w + gx
			var edge := gx == x or gx == x + w - 1 or gy == y or gy == y + h - 1
			if edge:
				grid[idx] = 1
				obs_kind[idx] = OK_BUILDING
			else:
				grid[idx] = 0
				obs_kind[idx] = OK_TREE
				indoor[idx] = 1
				tile_kind[idx] = TK_FLOOR
	# 门：主屋朝着营地（地图中心）开 —— 出门就进得去；普通房随机一边
	var door := Vector2i(x + w / 2, y)
	if is_main:
		var hcx := x + w / 2
		var hcy := y + h / 2
		var ccx := map_w / 2
		var ccy := map_h / 2
		if absi(hcx - ccx) > absi(hcy - ccy):
			door = Vector2i(x + w - 1 if ccx > hcx else x, hcy)
		else:
			door = Vector2i(hcx, y + h - 1 if ccy > hcy else y)
	else:
		match rng.randi_range(0, 3):
			0: door = Vector2i(x + w / 2, y)
			1: door = Vector2i(x + w / 2, y + h - 1)
			2: door = Vector2i(x, y + h / 2)
			3: door = Vector2i(x + w - 1, y + h / 2)
	var didx := door.y * map_w + door.x
	grid[didx] = 0              # 门洞能走
	indoor[didx] = 1           # 门算屋里
	tile_kind[didx] = TK_FLOOR
	door_cells[didx] = true
	house_doors.append(door)
	var hw := door.x == x or door.x == x + w - 1
	door_frames.append({"x": door.x, "y": door.y, "hw": hw})
	# 门外那一格：院子在哪儿、丧尸从哪儿出来，都靠它
	var dout := door
	if door.x == x:
		dout = Vector2i(x - 1, door.y)
	elif door.x == x + w - 1:
		dout = Vector2i(x + w, door.y)
	elif door.y == y:
		dout = Vector2i(door.x, y - 1)
	else:
		dout = Vector2i(door.x, y + h)
	door_out.append(dout)
	_carve_yard(r)


## 院子：房子外面一圈踩实的地。
## 院子单独记一份 —— 院里不长树、不堆废料，也得给道具留位置。
func _carve_yard(r: Rect2i) -> void:
	var yp := int(tune["village"].get("yard_pad", 2))
	for gy in range(r.position.y - yp, r.position.y + r.size.y + yp):
		for gx in range(r.position.x - yp, r.position.x + r.size.x + yp):
			if gx < 1 or gy < 1 or gx >= map_w - 1 or gy >= map_h - 1:
				continue
			var yi := gy * map_w + gx
			if grid[yi] == 0 and indoor[yi] == 0:
				tile_kind[yi] = TK_YARD
				yard_cells[yi] = true


## ══════════════════════════════════════════════════════════
##  自定义房子（房子编辑器导出的）
## ══════════════════════════════════════════════════════════

## 读 custom_houses.json。
## 两个地方都找：godot_demo 目录（开发时）、user://（打包以后）。
## 文件里可以是一栋房子，也可以是 {"houses": [ ... ]} 好几栋。
func _load_custom_houses() -> void:
	custom_houses.clear()
	# 打包以后放 user://；开发时放项目目录。
	#
	# **不走 res://** —— JSON 文件会被 Godot 当资源重新导入，
	# res:// 下的路径会指向导入产物，FileAccess 反而读不到原文件。
	# 直接把 res:// 变成真实目录来读，最稳。
	var paths: Array[String] = []
	paths.append("user://custom_houses.json")
	paths.append(ProjectSettings.globalize_path("res://").path_join("custom_houses.json"))
	for p in paths:
		if not FileAccess.file_exists(p):
			continue
		var f := FileAccess.open(p, FileAccess.READ)
		if f == null:
			continue
		var txt := f.get_as_text()
		f.close()
		var obj: Variant = JSON.parse_string(txt)
		if typeof(obj) != TYPE_DICTIONARY:
			continue
		var od: Dictionary = obj
		var arr: Array = od.get("houses", []) if od.has("houses") else [od]
		for item in arr:
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var cd: Dictionary = item
			if _custom_ok(cd):
				custom_houses.append(cd)
			else:
				# 文件不合法就说一声 —— 默默不生效是最难查的坑
				_say("自定义房子文件有问题，没读进来", 5.0)
				events.append({"k": "custom_bad"})


## 这份自定义房子数据合不合规
func _custom_ok(cd: Dictionary) -> bool:
	# 「cell」= 米/格。房子编辑器给的是 0.1（一个方块 10cm），
	# 老文件没这个字段就是 1（一个方块 1 米）。
	var cell := float(cd.get("cell", 1.0))
	if cell < 0.02 or cell > 2.0:
		return false
	var w := int(cd.get("w", 0))
	var h := int(cd.get("h", 0))
	var rows: Array = cd.get("grid", [])
	if w < 5 or h < 5 or w > 400 or h > 400:
		return false
	# 房子不能太大 —— 细格数 × 米/格 ≤ 40 米
	if float(w) * cell > 40.0 or float(h) * cell > 40.0:
		return false
	if rows.size() < h:
		return false
	for y in range(h):
		var row := String(rows[y])
		if row.length() < w:
			return false
	return true


## 这栋自定义房子在世界里占几个粗格（世界的格子是 1 米）。
func _custom_cells(ch: Dictionary) -> Vector2i:
	var cell := float(ch.get("cell", 1.0))
	var w := int(ch.get("w", 0))
	var h := int(ch.get("h", 0))
	return Vector2i(maxi(1, ceili(float(w) * cell)), maxi(1, ceili(float(h) * cell)))


## 把自定义房子摆进村子
func _place_custom_houses() -> void:
	var gap := int(tune["village"].get("house_gap", 5))
	for ch in custom_houses:
		if bool(ch.get("main", false)) and main_house.size != Vector2i.ZERO:
			continue        # 已经当主屋放过了
		var cs := _custom_cells(ch)
		var w := cs.x
		var h := cs.y
		for _k in range(500):
			var x := rng.randi_range(2, maxi(3, map_w - w - 3))
			var y := rng.randi_range(2, maxi(3, map_h - h - 3))
			var r := Rect2i(x, y, w, h)
			if _clash(r, gap):
				continue
			houses.append(r)
			_carve_custom(r, ch)
			break


## 按自定义布局挖一栋房子。
##
## grid 里每个字符：
##   # 外墙   | 内墙   + 门   W 窗   . 地板
## 门开在墙上，能走；窗也是墙，只是矮一截、带个玻璃。
func _carve_custom(r: Rect2i, ch: Dictionary) -> void:
	var x := r.position.x
	var y := r.position.y
	var cw := r.size.x
	var chh := r.size.y
	# 这栋是自定义的 —— main.gd 不给它套 1 米大屋顶，改画 10cm 的细屋檐
	custom_house_idx.append(houses.size() - 1)
	# 米/格。房子编辑器给 0.1（一个方块 10cm），老文件是 1（一个方块 1 米）。
	var cell := float(ch.get("cell", 1.0))
	var rows: Array = ch.get("grid", [])
	var fw := int(ch.get("w", cw))
	var fh := int(ch.get("h", chh))
	if fw <= 0 or fh <= 0 or cell <= 0.0:
		return

	# ── 细网格的字符表 ──
	var chars := PackedByteArray()
	chars.resize(fw * fh)
	for fy in fh:
		var row := String(rows[fy]) if fy < rows.size() else ""
		for fx in fw:
			var cc := " " if fx >= row.length() else row.substr(fx, 1)
			chars[fy * fw + fx] = cc.unicode_at(0)

	var per := maxi(1, int(round(1.0 / cell)))   # 一个粗格 = 几个细格

	# ── 哪些粗格里有门 ──
	# 玩家 0.6 米宽，10cm 的缝钻不过去。所以**门所在的粗格整个是通的**：
	# 那格里的墙全清掉，等于开一个 1 米宽的门洞。
	# 顺带记下门的细格位置和墙延展的方向 —— main.gd 照着画门框。
	var door_coarse := {}
	var door_fine := {}
	for cy in chh:
		for cx in cw:
			for fy in range(cy * per, mini((cy + 1) * per, fh)):
				for fx in range(cx * per, mini((cx + 1) * per, fw)):
					if int(chars[fy * fw + fx]) != CH_DOOR:
						continue
					# 墙往哪边延展？门洞就往哪边开 1 米
					var axis_y := _fine_wall_at(chars, fw, fh, fx, fy - 1) \
							or _fine_wall_at(chars, fw, fh, fx, fy + 1)
					door_coarse[cy * cw + cx] = true
					door_fine[cy * cw + cx] = {"fx": fx, "fy": fy, "axis_y": axis_y}
					break
				if door_fine.has(cy * cw + cx):
					break
	for k in door_coarse.keys():
		var cy2 := floori(float(k) / float(cw))
		var cx2 := int(k) - cy2 * cw
		for fy in range(cy2 * per, mini((cy2 + 1) * per, fh)):
			for fx in range(cx2 * per, mini((cx2 + 1) * per, fw)):
				var ii := fy * fw + fx
				var c2 := int(chars[ii])
				if c2 == CH_EDGE or c2 == CH_INNER or c2 == CH_WIN:
					chars[ii] = 32   # 空格

	# ── 逐粗格雕刻 ──
	# 墙：粗格挡路（流场、视线看的是粗格），但**画面上是 10cm 的细墙**，
	# 专门由 main.gd 的 _make_custom_fine 画。obs_kind 留 0，
	# 免得 1 米的大盒子又给它盖一层。
	var main_door := Vector2i(-1, -1)
	for cy in chh:
		for cx in cw:
			var idx := (y + cy) * map_w + (x + cx)
			var has_wall := false
			var has_win := false
			var has_floor := false
			var has_door := false
			for fy in range(cy * per, mini((cy + 1) * per, fh)):
				for fx in range(cx * per, mini((cx + 1) * per, fw)):
					var c3 := int(chars[fy * fw + fx])
					if c3 == CH_EDGE or c3 == CH_INNER:
						has_wall = true
					elif c3 == CH_WIN:
						has_win = true
					elif c3 == CH_FLOOR:
						has_floor = true
					elif c3 == CH_DOOR:
						has_door = true
			if has_wall or has_win:
				grid[idx] = 1
				obs_kind[idx] = 0
				indoor[idx] = 0
			else:
				grid[idx] = 0
				indoor[idx] = 1
				if has_floor or has_door:
					tile_kind[idx] = TK_FLOOR
			if has_door:
				door_cells[idx] = true
				var dinfo: Dictionary = door_fine.get(cy * cw + cx, {})
				door_frames.append({
					"x": x + cx, "y": y + cy,
					"hw": cx == 0 or cx == cw - 1, "fine": true,
					"ox": x, "oy": y, "cx": cx, "cy": cy,
					"cell": cell, "per": per,
					"fx": int(dinfo.get("fx", 0)), "fy": int(dinfo.get("fy", 0)),
					"axis_y": bool(dinfo.get("axis_y", false)),
				})
				if main_door.x < 0:
					main_door = Vector2i(x + cx, y + cy)

	# 细网格存下来 —— 渲染和碰撞都要用
	custom_fine.append({
		"x": x, "y": y, "fw": fw, "fh": fh, "cell": cell, "chars": chars,
	})

	# 主门：给丧尸留个出屋的方向，屋顶也在那儿断开一截
	if main_door.x >= 0:
		house_doors.append(main_door)
		var dout := main_door
		if main_door.x == x:
			dout = Vector2i(x - 1, main_door.y)
		elif main_door.x == x + cw - 1:
			dout = Vector2i(x + cw, main_door.y)
		elif main_door.y == y:
			dout = Vector2i(main_door.x, y - 1)
		else:
			dout = Vector2i(main_door.x, y + chh)
		door_out.append(dout)
		if dout.x > 0 and dout.y > 0 and dout.x < map_w - 1 and dout.y < map_h - 1:
			var oi := dout.y * map_w + dout.x
			grid[oi] = 0
			obs_kind[oi] = OK_TREE
			tile_kind[oi] = TK_YARD
			yard_cells[oi] = true
	# 房间名：走进去的时候 HUD 会告诉你「你在堂屋」
	# 房间在编辑器里是细格，这里换算成粗格（HUD 是按粗格查的）
	var hi := houses.size() - 1
	for rm in ch.get("rooms", []):
		if typeof(rm) != TYPE_DICTIONARY:
			continue
		var rd: Dictionary = rm
		house_rooms.append({
			"house": hi,
			"x": x + int(floor(float(rd.get("x", 0)) * cell)),
			"y": y + int(floor(float(rd.get("y", 0)) * cell)),
			"w": maxi(1, int(round(float(rd.get("w", 1)) * cell))),
			"h": maxi(1, int(round(float(rd.get("h", 1)) * cell))),
			"name": String(rd.get("name", "屋里")),
		})
	_carve_yard(r)


## 这一格是哪个房间？不在任何房间里就返回空串。


## 这一格是哪个房间？不在任何房间里就返回空串。
func room_at(gx: int, gy: int) -> String:
	for rr in house_rooms:
		var rd: Dictionary = rr
		var rx := int(rd["x"])
		var ry := int(rd["y"])
		if gx >= rx and gx < rx + int(rd["w"]) and gy >= ry and gy < ry + int(rd["h"]):
			return String(rd["name"])
	return ""


func _clash(r: Rect2i, pad: int) -> bool:
	for h in houses:
		if (h as Rect2i).grow(pad).intersects(r):
			return true
	return false


## 土路：把房子串起来。路只是画在空地上的颜色，不影响能不能走。
func _link_lanes() -> void:
	if houses.size() < 2:
		return
	for i in range(1, houses.size()):
		_lane(houses[i - 1], houses[i])
	for _k in range(int(tune["village"]["lane_extra"])):
		_lane(houses[rng.randi_range(0, houses.size() - 1)],
			houses[rng.randi_range(0, houses.size() - 1)])


func _lane(a: Rect2i, b: Rect2i) -> void:
	var w := int(tune["village"]["lane_width"])
	var ax := a.position.x + a.size.x / 2
	var ay := a.position.y + a.size.y / 2
	var bx := b.position.x + b.size.x / 2
	var by := b.position.y + b.size.y / 2
	if rng.randf() < 0.5:
		_lane_h(ax, bx, ay, w)
		_lane_v(ay, by, bx, w)
	else:
		_lane_v(ay, by, ax, w)
		_lane_h(ax, bx, by, w)


func _lane_h(x0: int, x1: int, gy: int, w: int) -> void:
	for gx in range(mini(x0, x1), maxi(x0, x1) + 1):
		for k in range(w):
			var yy := gy + k
			if gx < 1 or gx >= map_w - 1 or yy < 1 or yy >= map_h - 1:
				continue
			if grid[yy * map_w + gx] == 0:
				tile_kind[yy * map_w + gx] = TK_PATH


func _lane_v(y0: int, y1: int, gx: int, w: int) -> void:
	for gy in range(mini(y0, y1), maxi(y0, y1) + 1):
		for k in range(w):
			var xx := gx + k
			if xx < 1 or xx >= map_w - 1 or gy < 1 or gy >= map_h - 1:
				continue
			if grid[gy * map_w + xx] == 0:
				tile_kind[gy * map_w + xx] = TK_PATH


## 田块：耕过的地，一垄一垄
func _carve_fields() -> void:
	var want := int(tune["village"]["fields"])
	var sz: Array = tune["village"]["field_size"]
	for _i in range(want):
		for _k in range(60):
			var w := rng.randi_range(int(sz[0]) - 2, int(sz[0]) + 2)
			var h := rng.randi_range(int(sz[1]) - 2, int(sz[1]) + 2)
			var x := rng.randi_range(2, map_w - w - 3)
			var y := rng.randi_range(2, map_h - h - 3)
			var r := Rect2i(x, y, w, h)
			if _clash(r, 3):
				continue
			var bad := false
			for gy in range(y, y + h):
				for gx in range(x, x + w):
					if tile_kind[gy * map_w + gx] == TK_PATH:
						bad = true
						break
				if bad:
					break
			if bad:
				continue
			for gy in range(y, y + h):
				for gx in range(x, x + w):
					var fidx := gy * map_w + gx
					if grid[fidx] == 0 and indoor[fidx] == 0:
						tile_kind[fidx] = TK_FIELD
			break


## 村里的零碎：水井、稻草人、拖拉机、石磨、板车。
## 各占一格，而且那格也是**挡路的** —— 不能让人从水井里穿过去。
func _place_props() -> void:
	var kinds := ["well", "scarecrow", "tractor", "mill", "cart"]
	var want := int(tune["village"]["props"])
	for _i in range(want):
		for _k in range(60):
			var gx := rng.randi_range(2, map_w - 3)
			var gy := rng.randi_range(2, map_h - 3)
			var idx := gy * map_w + gx
			if grid[idx] != 0 or tile_kind[idx] != TK_YARD:
				continue
			if _near_door(gx, gy, 2):
				continue          # 别把水井堵在人家门口
			grid[idx] = 1
			obs_kind[idx] = OK_HAY      # 道具自己画，这一格不再走 MultiMesh
			props.append({"x": gx, "y": gy,
				"kind": kinds[rng.randi_range(0, kinds.size() - 1)],
				"rot": rng.randf_range(0.0, TAU)})
			break


## 废料堆：村里一堆一堆的锈铁。挡路，**拆开能出废铁**。
## 拆完那格就空了 —— 采伐不只是拿料，还在改地形。
func _place_scrap_piles() -> void:
	var want := int(tune["village"].get("scrap_piles", 0))
	for _i in range(want):
		for _k in range(40):
			var gx := rng.randi_range(2, map_w - 3)
			var gy := rng.randi_range(2, map_h - 3)
			var idx := gy * map_w + gx
			if grid[idx] != 0 or tile_kind[idx] == TK_PATH:
				continue
			if indoor[idx] == 1:
				continue          # 屋里不许堆废铁
			if yard_cells.has(idx):
				continue          # 院里也不堆 —— 免得堵着门
			grid[idx] = 1
			obs_kind[idx] = OK_SCRAP
			break


## 树丛：村边的林子、桃林、坟地那片树。
## 乡村不能是一马平川的空地 —— 没东西挡着，丧尸围不成阵，
## 玩家一路风筝就通关了，那不叫末日求生。
func _place_groves() -> void:
	var groves := int(tune["village"]["groves"])
	for _i in range(groves):
		var cx := rng.randi_range(3, map_w - 4)
		var cy := rng.randi_range(3, map_h - 4)
		var n := rng.randi_range(3, 9)
		for _k in range(n):
			var ox := rng.randi_range(-3, 3)
			var oy := rng.randi_range(-3, 3)
			var gx := cx + ox
			var gy := cy + oy
			if gx < 2 or gy < 2 or gx >= map_w - 2 or gy >= map_h - 2:
				continue
			var idx := gy * map_w + gx
			if grid[idx] != 0 or tile_kind[idx] == TK_PATH:
				continue
			if indoor[idx] == 1:
				continue          # 屋里不许长树
			if yard_cells.has(idx):
				continue          # 院里也不长 —— 院子是踩出来的空地
			grid[idx] = 1
			obs_kind[idx] = OK_TREE


## 零碎东西：柴垛、篱笆、树。挡路，也给丧尸当掩体。
func _scatter_clutter() -> void:
	for _i in range(int(tune["village"]["clutter"])):
		for _k in range(30):
			var gx := rng.randi_range(2, map_w - 3)
			var gy := rng.randi_range(2, map_h - 3)
			if grid[gy * map_w + gx] != 0:
				continue
			if tile_kind[gy * map_w + gx] == TK_PATH:
				continue
			if indoor[gy * map_w + gx] == 1:
				continue          # 屋里不许长柴垛和篱笆
			if yard_cells.has(gy * map_w + gx):
				continue          # 院里也不长 —— 那是人家晒东西的地方
			grid[gy * map_w + gx] = 1
			var r := rng.randf()
			if r < 0.40:
				obs_kind[gy * map_w + gx] = OK_FENCE
			elif r < 0.68:
				obs_kind[gy * map_w + gx] = OK_HAY
			else:
				obs_kind[gy * map_w + gx] = OK_TREE
			break

# ══════════════════════════════════════════════════════════
#  几何：网格、碰撞、视线、射线
# ══════════════════════════════════════════════════════════

func _walkable(gx: int, gy: int) -> bool:
	if gx < 0 or gy < 0 or gx >= map_w or gy >= map_h:
		return false
	return grid[gy * map_w + gx] == 0


## 这一格实不实心。
##
## 自定义房子的墙是 10cm 的细墙 —— 得按细网格判。
## 不然玩家会离着一堵看着只有 10cm 厚的墙还有一米远就被挡住（像撞空气）。
func _solid_at(p: Vector2) -> bool:
	# 细网格的判断直接写在这儿，不绕 _fine_char() ——
	# 这一行每秒要跑几万次，多一次函数调用就是实打实的钱。
	for hh in custom_fine:
		var hd: Dictionary = hh
		var c := float(hd["cell"])
		var fx := int(floor((p.x - float(hd["x"])) / c))
		var fy := int(floor((p.y - float(hd["y"])) / c))
		var fw := int(hd["fw"])
		var fh := int(hd["fh"])
		if fx < 0 or fy < 0 or fx >= fw or fy >= fh:
			continue
		var chars: PackedByteArray = hd["chars"]
		var cc := int(chars[fy * fw + fx])
		return cc == CH_EDGE or cc == CH_INNER or cc == CH_WIN
	return not _walkable(int(floor(p.x)), int(floor(p.y)))


## 自定义房子里的细格字符码；不在任何自定义房子里返回 -1。
func _fine_char(p: Vector2) -> int:
	for hh in custom_fine:
		var hd: Dictionary = hh
		var c := float(hd["cell"])
		var fx := int(floor((p.x - float(hd["x"])) / c))
		var fy := int(floor((p.y - float(hd["y"])) / c))
		var fw := int(hd["fw"])
		var fh := int(hd["fh"])
		if fx < 0 or fy < 0 or fx >= fw or fy >= fh:
			continue
		var chars: PackedByteArray = hd["chars"]
		return int(chars[fy * fw + fx])
	return -1


## 细网格里 (fx,fy) 那一格算不算墙
func _fine_wall_at(chars: PackedByteArray, fw: int, fh: int, fx: int, fy: int) -> bool:
	if fx < 0 or fy < 0 or fx >= fw or fy >= fh:
		return false
	var cc := int(chars[fy * fw + fx])
	return cc == CH_EDGE or cc == CH_INNER


func _blocked(p: Vector2, r: float) -> bool:
	# 玩家自己造的工事一样挡路 —— 不然就能穿墙跑了
	var gx := int(floor(p.x))
	var gy := int(floor(p.y))
	if gx < 0 or gy < 0 or gx >= map_w or gy >= map_h:
		return true
	if build_grid[gy * map_w + gx] != 0:
		return true
	# 墙：先测四个角
	if _solid_at(Vector2(p.x - r, p.y - r)):
		return true
	if _solid_at(Vector2(p.x + r, p.y - r)):
		return true
	if _solid_at(Vector2(p.x - r, p.y + r)):
		return true
	if _solid_at(Vector2(p.x + r, p.y + r)):
		return true
	# 四个角**不够** —— 自定义房子的墙只有 10cm 厚，
	# 正好能从一个角和下一个角中间钻过去，人会贴着墙穿过去。
	# 所以身体盖到的那一圈细格还得再查一遍。
	return _body_solid(p, r)


## 身体这个方框盖到的细格里，有没有实心的墙。
##
## 只在自定义房子附近才算 —— 离得远的直接跳过，不浪费时间。
func _body_solid(p: Vector2, r: float) -> bool:
	for hh in custom_fine:
		var hd: Dictionary = hh
		var c := float(hd["cell"])
		var hx := float(hd["x"])
		var hy := float(hd["y"])
		# 先拿方框比一下 —— 挨不着的直接跳过，省掉后面那堆除法
		if p.x + r < hx or p.x - r > hx + float(hd["fw"]) * c:
			continue
		if p.y + r < hy or p.y - r > hy + float(hd["fh"]) * c:
			continue
		var fx0 := int(floor((p.x - r - hx) / c))
		var fx1 := int(floor((p.x + r - hx) / c))
		var fy0 := int(floor((p.y - r - hy) / c))
		var fy1 := int(floor((p.y + r - hy) / c))
		if fx1 < 0 or fy1 < 0 or fx0 >= int(hd["fw"]) or fy0 >= int(hd["fh"]):
			continue		# 这栋房子离得远
		var chars: PackedByteArray = hd["chars"]
		for fy in range(maxi(0, fy0), mini(int(hd["fh"]), fy1 + 1)):
			for fx in range(maxi(0, fx0), mini(int(hd["fw"]), fx1 + 1)):
				var cc := int(chars[fy * int(hd["fw"]) + fx])
				if cc == CH_EDGE or cc == CH_INNER or cc == CH_WIN:
					return true
	return false


## 拆成 X、Y 两步走 —— 这样贴墙滑动是自然的，不用写斜向挤缝
func _move_axis(e: Dictionary, target: Vector2, r: float) -> void:
	var ox := float(e["x"])
	var oy := float(e["y"])
	if not _blocked(Vector2(target.x, oy), r):
		e["x"] = target.x
	if not _blocked(Vector2(float(e["x"]), target.y), r):
		e["y"] = target.y


func _los(x0: float, y0: float, x1: float, y1: float) -> bool:
	var dx := x1 - x0
	var dy := y1 - y0
	# 采样步长：普通地方 0.5 米够；自定义房子里是 10cm 细墙，
	# 0.5 米一采会整个漏掉墙 —— 丧尸会隔着墙看见你。
	# 步长必须比墙厚（10cm）小，否则还是可能从墙缝里穿过去。
	var step := 0.5
	if _ray_hits_fine(x0, y0, x1, y1):
		step = 0.09
	var steps := int(maxf(1.0, Vector2(dx, dy).length() / step))
	for i in range(1, steps):
		var sx := x0 + dx * i / steps
		var sy := y0 + dy * i / steps
		if _solid_at(Vector2(sx, sy)):
			return false
		# 只有路障挡视线。尖桩是矮的，1.05 米，挡不住 1.45 米的视线 ——
		# 丧尸看得见你，你也看得见它。这才是「刺」该有的用法。
		var gx := int(floor(sx))
		var gy := int(floor(sy))
		if gx >= 0 and gy >= 0 and gx < map_w and gy < map_h \
				and build_grid[gy * map_w + gx] == 1:
			return false
	return true


## 这条线会不会经过自定义房子（那里面是 10cm 细墙，得细看）
func _ray_hits_fine(x0: float, y0: float, x1: float, y1: float) -> bool:
	var minx := minf(x0, x1)
	var maxx := maxf(x0, x1)
	var miny := minf(y0, y1)
	var maxy := maxf(y0, y1)
	for hh in custom_fine:
		var hd: Dictionary = hh
		var c := float(hd["cell"])
		var hx := float(hd["x"])
		var hy := float(hd["y"])
		if maxx < hx or minx > hx + float(hd["fw"]) * c:
			continue
		if maxy < hy or miny > hy + float(hd["fh"]) * c:
			continue
		return true
	return false


# ── 给机器人用的寻路（反向 BFS）──────────────────────────
#
# 丧尸的流场是从**玩家**往外铺的（它们走向玩家），
# 方向正好反过来，不能拿来给自己导航。
# 这里另铺一张：nav[格] = 这一格到目标的最短步数。
# 机器人只会在直线方向卡住 —— 有了这张图，它就能绕着土房走。
var nav: PackedInt32Array = PackedInt32Array()
var nav_gx := -1
var nav_gy := -1
var nav_t := 0.0
const NAV_EVERY := 0.25

const NAV_DX: Array[int] = [1, -1, 0, 0]
const NAV_DY: Array[int] = [0, 0, 1, -1]


## 从 from 走向 to 该往哪走。返回零向量 = 走不动（不可达或就在旁边）。
##
## **直线走得到就别铺图** —— 铺一次要扫 2160 格，
## 机器人每帧都问一次的话自检直接跑不动。
## 只有真的被墙挡住了，才去铺那张反向 BFS 图。
func nav_dir(from: Vector2, to: Vector2, d: float) -> Vector2:
	var straight := to - from
	var steps := int(ceil(straight.length() * 2.0))
	var clear := true
	for k in range(steps + 1):
		var p := from.lerp(to, float(k) / float(maxi(1, steps)))
		var gx := int(floor(p.x))
		var gy := int(floor(p.y))
		if gx < 0 or gy < 0 or gx >= map_w or gy >= map_h or not _walkable(gx, gy):
			clear = false
			break
	if clear:
		return straight
	# 挡住了 —— 走导航图
	nav_t += d
	var tx := int(floor(to.x))
	var ty := int(floor(to.y))
	if nav.size() != map_w * map_h:
		nav_t = 0.0
		_nav_build(tx, ty)
	elif (tx != nav_gx or ty != nav_gy) and nav_t >= NAV_EVERY:
		nav_t = 0.0
		_nav_build(tx, ty)
	return _nav_step(from)


func _nav_build(tx: int, ty: int) -> void:
	nav_gx = tx
	nav_gy = ty
	nav.resize(map_w * map_h)
	nav.fill(-1)
	if tx < 0 or ty < 0 or tx >= map_w or ty >= map_h:
		return
	if not _walkable(tx, ty):
		return
	# 队列用 PackedInt32Array 存格子索引。
	# 用 Array[Vector2i] 的话每次 BFS 要分配两千多个对象 —— 自检直接跑不动。
	var q := PackedInt32Array()
	q.append(ty * map_w + tx)
	nav[ty * map_w + tx] = 0
	var head := 0
	while head < q.size():
		var ci := q[head]
		head += 1
		var cx := ci % map_w
		var cy := ci / map_w
		var d0 := nav[ci]
		for k in range(4):
			var nx := cx + NAV_DX[k]
			var ny := cy + NAV_DY[k]
			if nx < 0 or ny < 0 or nx >= map_w or ny >= map_h:
				continue
			if not _walkable(nx, ny):
				continue
			var ni := ny * map_w + nx
			if nav[ni] != -1:
				continue
			nav[ni] = d0 + 1
			q.append(ni)


func _nav_step(from: Vector2) -> Vector2:
	if nav.size() != map_w * map_h:
		return Vector2.ZERO
	var sx := int(floor(from.x))
	var sy := int(floor(from.y))
	if sx < 0 or sy < 0 or sx >= map_w or sy >= map_h:
		return Vector2.ZERO
	if not _walkable(sx, sy):
		return Vector2.ZERO
	var cur := nav[sy * map_w + sx]
	if cur <= 0:
		return Vector2.ZERO
	var bx := -1
	var by := -1
	var bestd := cur
	for k in range(4):
		var nx := sx + NAV_DX[k]
		var ny := sy + NAV_DY[k]
		if nx < 0 or ny < 0 or nx >= map_w or ny >= map_h:
			continue
		if not _walkable(nx, ny):
			continue
		var v := nav[ny * map_w + nx]
		if v >= 0 and v < bestd:
			bestd = v
			bx = nx
			by = ny
	if bx < 0:
		return Vector2.ZERO
	return Vector2(float(bx) + 0.5, float(by) + 0.5) - from


## 机器人：这一格能不能走到 to。走不到就别指望它过去。
func nav_reachable(from: Vector2, to: Vector2i) -> bool:
	var gx := to.x
	var gy := to.y
	if gx < 0 or gy < 0 or gx >= map_w or gy >= map_h:
		return false
	if not _walkable(gx, gy):
		return false
	var idx := gy * map_w + gx
	if nav.size() != map_w * map_h:
		return false
	return nav[idx] >= 0


# ── 流场寻路 ────────────────────────────────────────────

## 主角换格子了就重算一次 BFS。但必须再压一道时间闸：
## 贴着墙走的时候格子会来回跳，不压的话每帧都重算，几十只丧尸一起寻路直接卡死。
func _ensure_flow(d: float) -> void:
	flow_t += d
	if flow_t < FLOW_EVERY:
		return
	flow_t = 0.0
	var gx := int(floor(float(player["x"])))
	var gy := int(floor(float(player["y"])))
	if gx == flow_gx and gy == flow_gy and flow.size() == map_w * map_h:
		return
	flow_gx = gx
	flow_gy = gy
	flow.resize(map_w * map_h)
	flow.fill(-1)

	var sx := gx
	var sy := gy
	if not _walkable(sx, sy):
		# 万一脚踩进墙里（不该发生），找最近的可走格当源
		var found := false
		for r in range(1, 4):
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					if _walkable(gx + dx, gy + dy):
						sx = gx + dx
						sy = gy + dy
						found = true
						break
				if found:
					break
			if found:
				break
		if not found:
			flow_gx = -1
			flow_gy = -1
			return

	flow[sy * map_w + sx] = 0
	var q: Array[int] = [sy * map_w + sx]
	var head := 0
	while head < q.size():
		var idx := q[head]
		head += 1
		var cx := idx % map_w
		var cy := idx / map_w
		var d0 := flow[idx] + 1
		for k in range(8):
			# 这两行必须显式标 int：DIRX 是 const Array，取下标出来是 Variant，
			# 用 := 会推不出类型直接编译失败（踩过）
			var dx: int = DIRX[k]
			var dy: int = DIRY[k]
			var nx := cx + dx
			var ny := cy + dy
			if not _walkable(nx, ny):
				continue
			# 不许斜着切墙角 —— 否则会贴着墙缝穿过去
			if dx != 0 and dy != 0 and (not _walkable(cx + dx, cy) or not _walkable(cx, cy + dy)):
				continue
			var ni := ny * map_w + nx
			if flow[ni] != -1:
				continue
			flow[ni] = d0
			q.append(ni)


## 往流场里离主角更近的那一格走
func _flow_dir(pos: Vector2) -> Vector2:
	var cx := int(floor(pos.x))
	var cy := int(floor(pos.y))
	if cx < 0 or cy < 0 or cx >= map_w or cy >= map_h:
		return Vector2.ZERO
	var best := 0x7fffffff
	var bx := -1
	var by := -1
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			var nx := cx + dx
			var ny := cy + dy
			if not _walkable(nx, ny):
				continue
			var v := flow[ny * map_w + nx]
			if v < 0:
				continue
			if v < best:
				best = v
				bx = nx
				by = ny
	if bx < 0:
		return Vector2.ZERO
	return Vector2(bx + 0.5, by + 0.5) - pos


const DIRX := [1, -1, 0, 0, 1, 1, -1, -1]
const DIRY := [0, 0, 1, -1, 1, -1, 1, -1]


## 射线打到圆：返回沿射线的距离，没打中返回 -1
func _ray_circle(o: Vector2, d: Vector2, c: Vector2, r: float) -> float:
	var v := c - o
	var proj := v.dot(d)
	if proj <= 0.0:
		return -1.0
	var perp2 := v.length_squared() - proj * proj
	if perp2 > r * r:
		return -1.0
	return proj


## 射线打到墙：沿线一步步摸。路障也挡子弹。
func _wall_hit(o: Vector2, d: Vector2, maxd: float) -> float:
	var f := 0.22
	while f <= maxd:
		var p := o + d * f
		var gx := int(floor(p.x))
		var gy := int(floor(p.y))
		if not _walkable(gx, gy):
			return f
		if gx >= 0 and gy >= 0 and gx < map_w and gy < map_h \
				and build_grid[gy * map_w + gx] == 1:
			return f
		f += 0.22
	return maxd


func _zrad(z: Dictionary) -> float:
	var zi: Dictionary = zdef[String(z["id"])]
	return float(zi["radius"]) * float(z["scale"])


# ══════════════════════════════════════════════════════════
#  给主场景用的小工具
# ══════════════════════════════════════════════════════════

func drain_events() -> Array[Dictionary]:
	var out := events
	events = []
	return out


func _say(s: String, secs: float) -> void:
	msg = s
	msg_t = secs


func player_pos() -> Vector2:
	return Vector2(player["x"], player["y"])


func accuracy() -> float:
	if shots <= 0:
		return 0.0
	return float(hits) / float(shots)


## 只算枪。刀砍空了算「砍空了」，不算「没打中」。
func ranged_accuracy() -> float:
	if rshots <= 0:
		return 0.0
	return float(rhits) / float(rshots)


## 场上还活着的
func remaining() -> int:
	return _alive_count()


## 当前是白天还是夜里，剩多少秒
func phase_text() -> String:
	if over:
		return "结束了"
	var left := int(ceil(phase_len - phase_t))
	match day_phase:
		"day":
			if not bool(tune["cycle"].get("night_enabled", true)):
				return "白天 · 料 %d 堆" % res_nodes.size()
			return "白天 · 还有 %d 秒" % left
		"dusk":
			return "黄昏 · 还有 %d 秒" % left
		"night":
			return "第 %d 夜 · 还有 %d 秒 · 场上 %d 只" % [night_index, left, _alive_count()]
		"dawn":
			return "天亮了 · 还有 %d 秒" % left
	return ""


## 工地进度 0~1。没有工地返回 -1
func site_progress() -> float:
	if sites.is_empty():
		return -1.0
	var s: Dictionary = sites[0]
	return clampf(float(s["t"]) / maxf(0.1, float(s["build_time"])), 0.0, 1.0)


## 工地当前的状态文字，给 HUD 用
func site_text() -> String:
	if sites.is_empty():
		return ""
	var s: Dictionary = sites[0]
	var bd: Dictionary = bdef.get(String(s["id"]), {})
	if bd.is_empty():
		# 采集的活儿不在 bdef 里
		bd = gather_def.get(String(s["id"]), {})
	var pct := int(site_progress() * 100.0)
	if not bool(s.get("near", false)):
		return "施工中：%s %d%%（走远了，停工）" % [str(bd.get("name", "")), pct]
	return "施工中：%s %d%%" % [str(bd.get("name", "")), pct]


## 大标题：第几天 + 时段
func clock_text() -> String:
	match day_phase:
		"day":
			return "第 %d 天 · 白天" % day_count
		"dusk":
			return "第 %d 天 · 黄昏" % day_count
		"night":
			return "第 %d 夜" % night_index
		"dawn":
			return "第 %d 天 · 天亮" % (day_count + 1)
	return ""
