# ══════════════════════════════════════════════════════════════════
#  tools/selftest.gd — headless 验模拟核心
#
#  sim.gd 里没有 Node，所以它可以脱离渲染单独跑。
#  这个脚本就是拿来干这件事的：不开窗口，灌输入，跑几千帧，看数值合不合理。
#
#  用法（在 godot_demo 目录里）：
#      "…\Godot_v4.7.2-stable_win64.exe" --headless --path . --script res://tools/selftest.gd
#
#  退出码 0 = 通过，1 = 有问题。
# ══════════════════════════════════════════════════════════════════
extends SceneTree

const TRIALS := 2
const SECONDS := 900.0
const DT := 1.0 / 60.0


func _initialize() -> void:
	var raw := FileAccess.get_file_as_string("res://data/tune.json")
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		printerr("[FAIL] tune.json 解析失败")
		quit(1)
		return
	var tune: Dictionary = parsed

	var bad := 0
	print("═══════════════════════════════════════")
	print("  长夜 · 末日求生 —— 模拟核心自检")
	print("═══════════════════════════════════════")

	# 渲染层的语法错现在也拦得住
	bad += _check_scripts()

	# M3 专项：室内外分区 / 分类完整性 / 三件新工事
	bad += _check_m3(tune)

	# M4 专项：采集动作 / 零件资源 / 四件新工事
	bad += _check_m4(tune)

	for trial in range(TRIALS):
		# 一局跑完整昼夜，一局跑「无尽白天」沙盒 —— 两种模式都得验
		var endless := trial == 1
		var t2: Dictionary = tune.duplicate(true)
		t2["cycle"]["night_enabled"] = not endless
		var r := _run_one(t2, 20000 + trial * 7)
		var mode := "无尽白天" if endless else "完整昼夜"
		print("[局 %d · %s] 撑到第 %d 天 / 第 %d 夜　击杀=%d 爆头=%d 手上的=%s 捡到手枪=%s 枪法=%d%%（%d 发） 撑了 %.0f 秒 残血=%.0f"
			% [trial + 1, mode, r["day"], r["night"], r["kills"], r["head"], r["wep"],
				"是" if r["bag"] else "否", int(r["acc"] * 100.0), r["rshots"], r["t"], r["hp"]])
		print("       场上峰值=%d 通路=%d%% 料堆=%d 木料=%d 废铁=%d 建成=%d 塌了=%d 晨光烧掉=%d 啃墙=%d"
			% [r["peak"], r["open"], r["resn"], r["wood"], r["scrap"],
				r["done"], r["broken"], r["burned"], r["bhit"]])
		print("       营地格=%d 建筑=%d 工地=%d 天数推进=%d 白天场上怪=%d 刷料=%d 捡料=%d"
			% [r["zone"], r["blds"], r["sites"], r["days"], r["dayz"], r["resp"], r["resc"]])

		if r["kills"] <= 0 and not endless:
			printerr("  [FAIL] 一只都没打死 —— 武器多半没生效")
			bad += 1
		if r["t"] < 60.0:
			printerr("  [FAIL] 60 秒就结束了，难度或判定有问题")
			bad += 1
		if r["peak"] <= 0 and not endless:
			printerr("  [FAIL] 一只丧尸都没刷出来")
			bad += 1
		if r["left"] < 0:
			printerr("  [FAIL] 场上僵尸数出现负数")
			bad += 1
		if r["zone"] <= 0:
			printerr("  [FAIL] 营地范围里一格能建的地方都没有 —— 建造没得建")
			bad += 1
		if r["resn"] <= 0:
			printerr("  [FAIL] 白天一个料堆都没刷出来 —— 采集链断了")
			bad += 1
		if r["resc"] <= 0:
			printerr("  [FAIL] 一份料都没捡到 —— 拾取判定坏了")
			bad += 1
		if r["done"] <= 0:
			printerr("  [FAIL] 一件工事都没造完 —— 施工系统坏了")
			bad += 1
		if r["blds"] <= 0:
			printerr("  [FAIL] 营地里一件成品工事都没有")
			bad += 1
		# 完整昼夜模式才有夜晚可验
		if not endless:
			if r["night"] < 1:
				printerr("  [FAIL] 连第一夜都没熬到 —— 昼夜时钟没走起来")
				bad += 1
			if r["day"] < 2:
				printerr("  [FAIL] 天没亮过 —— day 没推进")
				bad += 1
			if r["dayz"] > 0:
				printerr("  [FAIL] 白天场上有 %d 只丧尸 —— 晨光没把它们烧掉" % r["dayz"])
				bad += 1
		else:
			# 无尽白天：天数不该推进（白天不结束），但料得一直有
			if r["days"] > 2:
				printerr("  [FAIL] 无尽白天模式里天数推进到 %d —— 白天还是结束了" % r["days"])
				bad += 1
			if r["resn"] <= 0:
				printerr("  [FAIL] 无尽白天模式里料堆被捡光了 —— 补料没生效")
				bad += 1
			if r["resp"] <= 10:
				printerr("  [FAIL] 无尽白天只刷出了 %d 堆料 —— 补料没生效（起始 %d 堆）" % [r["resp"], 10])
				bad += 1
		# 枪法检查只看远程：刀贴脸砍，打不空是应该的
		if int(r["rshots"]) >= 10 and r["acc"] > 0.95:
			printerr("  [FAIL] 远程命中率 %.0f%% —— 判定太宽，几乎打不空" % (r["acc"] * 100.0))
			bad += 1
		if r["kills"] > 0 and float(r["head"]) > float(r["kills"]) * 4.0:
			printerr("  [FAIL] 爆头 %d 比击杀 %d 还离谱 —— 头判太大" % [r["head"], r["kills"]])
			bad += 1
		# 托管机器人瞄的是身子，不是头。爆头率还很高就说明头判又漏了。
		if r["kills"] >= 20 and float(r["head"]) > float(r["kills"]) * 0.5:
			printerr("  [FAIL] 爆头 %d / 击杀 %d —— 瞄身子也爆头，头判判太宽" % [r["head"], r["kills"]])
			bad += 1
		if r["hp"] < 0.0 or r["hp"] > 100.0:
			printerr("  [FAIL] 血量越界：%.1f" % r["hp"])
			bad += 1

	print("───────────────────────────────────────")
	if bad == 0:
		print("  全部通过")
		quit(0)
	else:
		printerr("  %d 项不通过" % bad)
		quit(1)


## 把工程里所有 .gd 都 load 一遍。
## 渲染层的缩进错、类型错、拼写错，headless 跑模拟是抓不到的 ——
## 那样 bug 会一直藏到开窗口那一刻才炸。这里让它当场炸。
func _check_scripts() -> int:
	var bad := 0
	for path in _gd_files("res://"):
		if load(path) == null:
			printerr("  [FAIL] %s 编译不过" % path)
			bad += 1
	return bad


func _gd_files(dir_path: String) -> Array[String]:
	var out: Array[String] = []
	var d := DirAccess.open(dir_path)
	if d == null:
		return out
	d.list_dir_begin()
	var n := d.get_next()
	while n != "":
		if d.current_is_dir():
			if not n.begins_with("."):
				out.append_array(_gd_files(dir_path.path_join(n)))
		elif n.ends_with(".gd"):
			out.append(dir_path.path_join(n))
		n = d.get_next()
	d.list_dir_end()
	return out


## M3 专项检查：室内/室外分区、分类完整性、三件新工事的行为。
##
## 这些**不走托管机器人** —— 直接调 sim 的 API，结果确定。
## 机器人的寻路是直线，室内外一分开它就会卡住，不能拿来当判据。
func _check_m3(tune: Dictionary) -> int:
	var bad := 0
	var s := Sim.new()
	s.setup(tune, 90210)

	# ── 1. 分类完整性 ────────────────────────────────
	var cats := {}
	var places := {}
	for bid in s.border:
		var bd: Dictionary = s.bdef.get(bid, {})
		cats[String(bd.get("cat", ""))] = true
		places[String(bd.get("place", ""))] = true
	for need in ["生存", "防御", "攻击"]:
		if not cats.has(need):
			printerr("  [FAIL] 没有「%s」这一类工事" % need)
			bad += 1
	for need2 in ["in", "out"]:
		if not places.has(need2):
			printerr("  [FAIL] 没有「%s」这一类位置的工事" % need2)
			bad += 1

	# ── 2. 地图里得真的有里屋、有门 ─────────────────────
	var indoor_n := 0
	var door_n := 0
	for i in range(s.indoor.size()):
		if s.indoor[i] == 1:
			indoor_n += 1
		if s.door_cells.has(i):
			door_n += 1
	if indoor_n <= 0:
		printerr("  [FAIL] 地图上一格室内都没有 —— 房子没挖里屋")
		bad += 1
	if door_n <= 0:
		printerr("  [FAIL] 地图上一个门都没有 —— 房子没开门洞")
		bad += 1
	if s.main_house.size == Vector2i.ZERO:
		printerr("  [FAIL] 营地旁边没有主屋 —— 室内建造没地方建")
		bad += 1

	# ── 3. 位置分区：室内工事和室外工事不能串台 ──────────
	var in_cell := Vector2i(-1, -1)
	var in_cell_nodoor := Vector2i(-1, -1)
	var out_cell := Vector2i(-1, -1)
	var door_cell := Vector2i(-1, -1)
	for gy in range(1, s.map_h - 1):
		for gx in range(1, s.map_w - 1):
			if s.can_place_in(gx, gy, true) and in_cell.x < 0:
				in_cell = Vector2i(gx, gy)
			if s.can_place_in(gx, gy, true) and not s.is_door(gx, gy) and in_cell_nodoor.x < 0:
				in_cell_nodoor = Vector2i(gx, gy)
			if s.can_place_in(gx, gy, false) and out_cell.x < 0:
				out_cell = Vector2i(gx, gy)
			if s.is_door(gx, gy) and s.can_place_in(gx, gy, true) and door_cell.x < 0:
				door_cell = Vector2i(gx, gy)
	if in_cell.x < 0:
		printerr("  [FAIL] 营地圈里一格室内能建的地方都没有")
		bad += 1
	if out_cell.x < 0:
		printerr("  [FAIL] 营地圈里一格室外能建的地方都没有")
		bad += 1
	if door_cell.x < 0:
		printerr("  [FAIL] 营地圈里没有一个门框能闩")
		bad += 1

	if in_cell.x >= 0 and out_cell.x >= 0:
		s.res_stocks["wood"] = 99
		s.res_stocks["scrap"] = 99
		# 室外工事建进屋里 → 必须失败
		if s.build_at(in_cell.x, in_cell.y, "spike"):
			printerr("  [FAIL] 尖桩建进了屋里 —— 室内外没分开")
			bad += 1
			s.sites.clear()
		# 室内工事建到屋外 → 必须失败
		if s.build_at(out_cell.x, out_cell.y, "shelf"):
			printerr("  [FAIL] 储物架建到了屋外 —— 室内外没分开")
			bad += 1
			s.sites.clear()
		# 门闩建在不是门的地方 → 必须失败
		if in_cell_nodoor.x >= 0 and s.build_at(in_cell_nodoor.x, in_cell_nodoor.y, "doorbar"):
			printerr("  [FAIL] 门闩建在了不是门框的地方")
			bad += 1
			s.sites.clear()

	# ── 4. 门闩：闩上就封门，拆了又通开 ────────────────
	if door_cell.x >= 0:
		s.sites.clear()
		if s.build_at(door_cell.x, door_cell.y, "doorbar"):
			s._finish_site(s.sites[0].duplicate())
			var didx := door_cell.y * s.map_w + door_cell.x
			if s.grid[didx] != 1:
				printerr("  [FAIL] 门闩闩上了门还是能走")
				bad += 1
			if not s.remove_at(door_cell.x, door_cell.y):
				printerr("  [FAIL] 门闩拆不掉")
				bad += 1
			elif s.grid[didx] != 0:
				printerr("  [FAIL] 门闩拆了门还是封着")
				bad += 1
		else:
			printerr("  [FAIL] 门框上闩不了门闩")
			bad += 1

	# ── 5. 储物架：加上携带上限 ──────────────────────
	var cap0 := s.carry_cap("wood")
	s.buildings.append({"id": "shelf", "x": 1, "y": 1, "hp": 120.0, "hp_max": 120.0,
		"atk_cd": 0.0, "cd": 0.0, "t": 0.0, "rot": 0.0})
	var cap1 := s.carry_cap("wood")
	if cap1 <= cap0:
		printerr("  [FAIL] 储物架没提高携带上限（%d → %d）" % [cap0, cap1])
		bad += 1
	s.buildings.clear()

	# ── 6. 弩台：守门自动射，每发烧一份废铁 ─────────────
	var ball := ""
	for bid in s.border:
		if String(s.bdef[bid].get("cat", "")) == "攻击" and String(s.bdef[bid].get("place", "")) == "in":
			ball = bid
			break
	if ball == "":
		printerr("  [FAIL] 没有室内攻击类工事")
		bad += 1
	elif door_cell.x >= 0:
		s.buildings.append({"id": ball, "x": door_cell.x, "y": door_cell.y,
			"hp": 150.0, "hp_max": 150.0, "atk_cd": 0.0, "cd": 0.0, "t": 0.0, "rot": 0.0})
		s.res_stocks["scrap"] = 5
		# 在门口放一只丧尸
		var dz := Vector2(float(door_cell.x) + 0.5, float(door_cell.y) + 0.5)
		var z := {"uid": 999001, "id": "walker", "x": dz.x, "y": dz.y,
			"hp": 9999.0, "hp_max": 9999.0, "dead": false,
			"hit_t": 0.0, "kx": 0.0, "ky": 0.0, "scale": 1.0, "spd_mult": 1.0}
		s.zombies.append(z)
		var scrap0 := int(s.res_stocks.get("scrap", 0))
		s._tick_turrets(0.016)
		var scrap1 := int(s.res_stocks.get("scrap", 0))
		if scrap1 >= scrap0:
			printerr("  [FAIL] 弩台开了一枪却没烧废铁（%d → %d）" % [scrap0, scrap1])
			bad += 1
		if float(z["hp"]) >= 9999.0:
			printerr("  [FAIL] 弩台没打中门口的丧尸")
			bad += 1

	return bad


## 把手上的采集活儿跑完（人得在旁边，模拟里已经把人放好了）
func _run_gather(s: Sim) -> void:
	for i in range(900):
		s._tick_sites(0.016)
		if s.sites.is_empty():
			return


## 第 hi 栋屋里的一格（能走的那种），没有就返回 (-1,-1)
func _house_cell(s: Sim, hi: int) -> Vector2i:
	if hi < 0 or hi >= s.houses.size():
		return Vector2i(-1, -1)
	var r: Rect2i = s.houses[hi]
	for gy in range(r.position.y, r.position.y + r.size.y):
		for gx in range(r.position.x, r.position.x + r.size.x):
			if s.indoor[gy * s.map_w + gx] == 1:
				return Vector2i(gx, gy)
	return Vector2i(-1, -1)


## M4 专项检查：采集（伐木 / 拆废料 / 搜屋）、零件资源、四件新工事。
##
## 采集是这一版的核心：料不再是「走过去捡」，而是「花时间干出来」。
## 所以这几条断言盯的是**产出对不对**、**地形变没变**、**上限守没守住**。
func _check_m4(tune: Dictionary) -> int:
	var bad := 0
	var s := Sim.new()
	s.setup(tune, 90211)

	# ── 1. 三个采集动作都在 ─────────────────────────────
	for gid in ["chop", "salvage", "loot"]:
		if not s.gather_def.has(gid):
			printerr("  [FAIL] 少了采集动作：%s" % gid)
			bad += 1

	# ── 2. 地图上三种目标都找得到 ───────────────────────
	var tree_cell := Vector2i(-1, -1)
	var junk_cell := Vector2i(-1, -1)
	for gy in range(1, s.map_h - 1):
		for gx in range(1, s.map_w - 1):
			var idx := gy * s.map_w + gx
			if tree_cell.x < 0 and s.grid[idx] == 1 and s.obs_kind[idx] == s.OK_TREE \
					and s.indoor[idx] == 0:
				tree_cell = Vector2i(gx, gy)
			if junk_cell.x < 0 and s.grid[idx] == 1 and s.obs_kind[idx] == s.OK_SCRAP:
				junk_cell = Vector2i(gx, gy)
	if tree_cell.x < 0:
		printerr("  [FAIL] 地图上一棵树都没有")
		bad += 1
	if junk_cell.x < 0:
		printerr("  [FAIL] 地图上一个废料堆都没有")
		bad += 1

	# ── 3. 伐木：树倒了，木头进背包 ─────────────────────
	if tree_cell.x >= 0:
		s.res_stocks["wood"] = 0
		s.sites.clear()
		s.player["x"] = float(tree_cell.x) + 0.5
		s.player["y"] = float(tree_cell.y) + 0.5
		if not s.scavenge_at(tree_cell.x, tree_cell.y, "chop"):
			printerr("  [FAIL] 树不能砍")
			bad += 1
		else:
			_run_gather(s)
			var tidx := tree_cell.y * s.map_w + tree_cell.x
			if s.grid[tidx] != 0:
				printerr("  [FAIL] 砍完树还在原地")
				bad += 1
			if int(s.res_stocks.get("wood", 0)) <= 0:
				printerr("  [FAIL] 砍完树没出木头")
				bad += 1
	else:
		bad += 1

	# ── 4. 拆废料：堆没了，废铁进背包 ───────────────────
	if junk_cell.x >= 0:
		s.res_stocks["scrap"] = 0
		s.sites.clear()
		s.player["x"] = float(junk_cell.x) + 0.5
		s.player["y"] = float(junk_cell.y) + 0.5
		if not s.scavenge_at(junk_cell.x, junk_cell.y, "salvage"):
			printerr("  [FAIL] 废料堆不能拆")
			bad += 1
		else:
			_run_gather(s)
			var jidx := junk_cell.y * s.map_w + junk_cell.x
			if s.grid[jidx] != 0:
				printerr("  [FAIL] 拆完废料堆还堵在那儿")
				bad += 1
			if int(s.res_stocks.get("scrap", 0)) <= 0:
				printerr("  [FAIL] 拆完废料堆没出废铁")
				bad += 1
	else:
		bad += 1

	# ── 5. 搜屋：出零件，一间屋只能搜一次 ───────────────
	var hc0 := _house_cell(s, 0)
	var hc1 := _house_cell(s, 1)
	if hc0.x < 0 or hc1.x < 0:
		printerr("  [FAIL] 屋里一格能走的都没有")
		bad += 1
	else:
		# 第一间：先塞个工具箱，应该多搜出一份
		s.buildings.append({"id": "toolbox", "x": hc0.x, "y": hc0.y, "hp": 80.0,
			"hp_max": 80.0, "atk_cd": 0.0, "cd": 0.0, "t": 0.0, "rot": 0.0})
		s.res_stocks["parts"] = 0
		s.sites.clear()
		s.player["x"] = float(hc0.x) + 0.5
		s.player["y"] = float(hc0.y) + 0.5
		if not s.scavenge_at(hc0.x, hc0.y, "loot"):
			printerr("  [FAIL] 屋里搜不了")
			bad += 1
		else:
			_run_gather(s)
			var p0 := int(s.res_stocks.get("parts", 0))
			if p0 < 2:
				printerr("  [FAIL] 屋里有工具箱却只搜出 %d 份零件（该是 2）" % p0)
				bad += 1
		# 同一间屋不能搜第二次
		s.sites.clear()
		if s.scavenge_at(hc0.x, hc0.y, "loot"):
			printerr("  [FAIL] 同一间屋能搜两次")
			bad += 1
		# 第二间：没工具箱，一份
		s.buildings.clear()
		s.res_stocks["parts"] = 0
		s.sites.clear()
		s.player["x"] = float(hc1.x) + 0.5
		s.player["y"] = float(hc1.y) + 0.5
		if s.scavenge_at(hc1.x, hc1.y, "loot"):
			_run_gather(s)
			if int(s.res_stocks.get("parts", 0)) != 1:
				printerr("  [FAIL] 没工具箱的屋应该只搜出 1 份零件，实际 %d"
					% int(s.res_stocks.get("parts", 0)))
				bad += 1
		else:
			printerr("  [FAIL] 第二间屋搜不了")
			bad += 1
		# 站到屋外就不许搜屋了
		s.sites.clear()
		s.player["x"] = float(hc1.x) + 0.5
		s.player["y"] = float(hc1.y) + 0.5
		var outside := Vector2i(-1, -1)
		for gy in range(1, s.map_h - 1):
			for gx in range(1, s.map_w - 1):
				if s.indoor[gy * s.map_w + gx] == 0 and s.grid[gy * s.map_w + gx] == 0:
					outside = Vector2i(gx, gy)
					break
			if outside.x >= 0:
				break
		if outside.x >= 0:
			s.player["x"] = float(outside.x) + 0.5
			s.player["y"] = float(outside.y) + 0.5
			if s.scavenge_at(hc1.x, hc1.y, "loot"):
				printerr("  [FAIL] 站在屋外也能搜屋")
				bad += 1

	# ── 6. 携带上限：装满了，多余的掉在地上 ─────────────
	var hc2 := _house_cell(s, 2)
	if hc2.x >= 0:
		var cap := s.carry_cap("parts")
		s.buildings.clear()
		s.res_stocks["parts"] = cap
		s.sites.clear()
		s.player["x"] = float(hc2.x) + 0.5
		s.player["y"] = float(hc2.y) + 0.5
		var nodes0 := s.res_nodes.size()
		if s.scavenge_at(hc2.x, hc2.y, "loot"):
			_run_gather(s)
			if int(s.res_stocks.get("parts", 0)) != cap:
				printerr("  [FAIL] 装满了还往背包里塞（%d/%d）"
					% [int(s.res_stocks.get("parts", 0)), cap])
				bad += 1
			if s.res_nodes.size() <= nodes0:
				printerr("  [FAIL] 装不下的零件没掉在地上")
				bad += 1
		s.res_nodes.clear()
	else:
		bad += 1

	# ── 7. 铁闸门：只能闩门框，闩上封门 ────────────────
	# 门得在营地圈内（能建的地方），主屋那扇门正好在营地边上
	var door := Vector2i(-1, -1)
	for gy in range(1, s.map_h - 1):
		for gx in range(1, s.map_w - 1):
			if s.is_door(gx, gy) and s.can_place_in(gx, gy, true):
				door = Vector2i(gx, gy)
				break
		if door.x >= 0:
			break
	if door.x < 0:
		printerr("  [FAIL] 地图上一个门都没有")
		bad += 1
	else:
		s.buildings.clear()
		s.sites.clear()
		s.res_stocks["wood"] = 99
		s.res_stocks["scrap"] = 99
		s.res_stocks["parts"] = 99
		# 门框上建得了，闩上封门，拆了又通开
		if not s.build_at(door.x, door.y, "irongate"):
			printerr("  [FAIL] 门框上建不了铁闸门")
			bad += 1
		else:
			s._finish_site(s.sites[0].duplicate())
			var didx := door.y * s.map_w + door.x
			if s.grid[didx] != 1:
				printerr("  [FAIL] 铁闸门闩上了门还是能走")
				bad += 1
			if not s.remove_at(door.x, door.y):
				printerr("  [FAIL] 铁闸门拆不掉")
				bad += 1
			elif s.grid[didx] != 0:
				printerr("  [FAIL] 铁闸门拆了门还是封着")
				bad += 1
		# 不是门框的地方建不了
		var nodoor := Vector2i(-1, -1)
		for gy in range(1, s.map_h - 1):
			for gx in range(1, s.map_w - 1):
				if s.indoor[gy * s.map_w + gx] == 1 and not s.is_door(gx, gy) \
						and s.can_place_in(gx, gy, true):
					nodoor = Vector2i(gx, gy)
					break
			if nodoor.x >= 0:
				break
		if nodoor.x >= 0:
			s.sites.clear()
			if s.build_at(nodoor.x, nodoor.y, "irongate"):
				printerr("  [FAIL] 铁闸门闩在了不是门框的地方")
				bad += 1
		s.buildings.clear()

	# ── 8. 火雷：一次炸一片 ─────────────────────────────
	var fm_cell := Vector2i(-1, -1)
	for gy in range(2, s.map_h - 2):
		for gx in range(2, s.map_w - 2):
			var idx2 := gy * s.map_w + gx
			if s.grid[idx2] == 0 and s.indoor[idx2] == 0:
				fm_cell = Vector2i(gx, gy)
				break
		if fm_cell.x >= 0:
			break
	if fm_cell.x < 0:
		printerr("  [FAIL] 找不到能放火雷的空地")
		bad += 1
	else:
		s.buildings.clear()
		s.buildings.append({"id": "firemine", "x": fm_cell.x, "y": fm_cell.y, "hp": 0.0,
			"hp_max": 0.0, "atk_cd": 0.0, "cd": 0.0, "t": 0.0, "rot": 0.0})
		s.zombies.clear()
		var hurt := 0
		for k in range(3):
			var ox := 0.30 + 0.25 * float(k)
			s.zombies.append({"uid": 999100 + k, "id": "walker",
				"x": float(fm_cell.x) + 0.5 + ox, "y": float(fm_cell.y) + 0.5,
				"hp": 9999.0, "hp_max": 9999.0, "dead": false,
				"hit_t": 0.0, "kx": 0.0, "ky": 0.0, "scale": 1.0, "spd_mult": 1.0})
		s._tick_traps(0.016)
		for zz in s.zombies:
			var z: Dictionary = zz
			if float(z["hp"]) < 9999.0:
				hurt += 1
		if hurt < 2:
			printerr("  [FAIL] 火雷只炸到 %d 只（该是一片）" % hurt)
			bad += 1
		s.buildings.clear()
		s.zombies.clear()

	# ── 9. 草铺：站上去体力回得快 ───────────────────────
	if fm_cell.x >= 0:
		s.buildings.clear()
		s.player["x"] = float(fm_cell.x) + 0.5
		s.player["y"] = float(fm_cell.y) + 0.5
		var m0 := s._bed_mult()
		s.buildings.append({"id": "bedroll", "x": fm_cell.x, "y": fm_cell.y, "hp": 60.0,
			"hp_max": 60.0, "atk_cd": 0.0, "cd": 0.0, "t": 0.0, "rot": 0.0})
		var m1 := s._bed_mult()
		if m1 <= m0:
			printerr("  [FAIL] 站上草铺体力没回得更快（%f → %f）" % [m0, m1])
			bad += 1
		s.buildings.clear()

	return bad


func _run_one(tune: Dictionary, seed_val: int) -> Dictionary:
	var s := Sim.new()
	s.setup(tune, seed_val)
	_reset_bot(seed_val)
	var zone := _zone_cells(s)   # 开工之前先量一次营地有多大

	var open := 0
	for i in range(s.grid.size()):
		if s.grid[i] == 0:
			open += 1
	open = open * 100 / maxi(1, s.grid.size())

	var peak := 0
	var max_day_z := 0
	var steps := int(SECONDS / DT)
	var last_t := -1.0
	var built := 0
	var broken := 0
	var prev_blds := 0
	var max_res := 0
	for _i in range(steps):
		_drive(s, DT)
		s.step(DT)
		peak = maxi(peak, s.zombies.size())
		max_res = maxi(max_res, s.res_nodes.size())
		# 建造数掉了 = 有工事被丧尸撞塌
		if s.buildings.size() < prev_blds:
			broken += prev_blds - s.buildings.size()
		prev_blds = s.buildings.size()
		built = maxi(built, s.buildings.size())
		# 白天场上不该有活着的丧尸
		if s.day_phase == "day" or s.day_phase == "dusk":
			var alive := 0
			for z in s.zombies:
				if not z["dead"]:
					alive += 1
			max_day_z = maxi(max_day_z, alive)
		# 每 60 模拟秒报一声 —— 免得跑半天不知道是慢还是死循环
		if s.t - last_t >= 60.0:
			last_t = s.t
			print("    … %3.0fs  第%d天/第%d夜  阶段=%s  击杀%d  场上%d  残血%.0f  料=%d 木%d 铁%d  建%d"
				% [s.t, s.day_count, s.night_index, s.day_phase, s.kills, s.zombies.size(),
					s.player["hp"], s.res_nodes.size(), s.res_stocks["wood"], s.res_stocks["scrap"],
					s.buildings.size()])
		if s.over:
			break

	return {
		"day": s.day_count, "night": s.night_index,
		"kills": s.kills, "head": s.headshots,
		"acc": s.ranged_accuracy(), "rshots": s.rshots,
		"t": s.t, "hp": s.player["hp"],
		"left": s.zombies.size(), "peak": peak,
		"open": open,
		"wep": String(s.player["wep"]), "bag": s.owns("pistol"),
		"zone": zone, "blds": built, "broken": broken,
		"done": s.built_done, "sites": s.sites.size(),
		"resn": max_res,
		"wood": int(s.res_stocks["wood"]), "scrap": int(s.res_stocks["scrap"]),
		"burned": s.burned, "dayz": max_day_z, "nights": s.night_index,
		"days": s.day_count, "bhit": s.bld_hits,
		"resp": s.res_spawned, "resc": s.res_collected,
	}


# ── 托管玩家 ────────────────────────────────────────────
#  一个很笨的玩家：会走位、会追着打，但瞄不准、也会卡墙。
#  「瞄不准」是故意的 —— 真实玩家不是自瞄，命中率本来就该有个上限。
#  「卡墙」也是故意的 —— sim.gd 里的流场要是没修好，这里就会暴露成波次打不完。
#  白天它会捡料、会把料换成工事 —— 建造那条链也得在这儿过一遍。
var _rng := RandomNumberGenerator.new()
var _last_me := Vector2.ZERO
var _stuck_t := 0.0
var _avoid := Vector2.ZERO
var _avoid_t := 0.0
var _aim_off := Vector2.ZERO
var _aim_t := 0.0
var _broken_seen := 0
var _tgt_res := Vector2.ZERO        # 正在追的料堆（目标粘住，别每帧改主意）
var _tgt_t := 0.0                   # 追这个料堆多久了（太久就放弃）
var _built_seen := 0


func _reset_bot(seed_val: int) -> void:
	_rng.seed = seed_val
	_stuck_t = 0.0
	_avoid_t = 0.0
	_aim_t = 0.0
	_aim_off = Vector2.ZERO
	_broken_seen = 0
	_built_seen = 0


func _drive(s: Sim, dt: float) -> void:
	var me := s.player_pos()

	# 白天优先搞建设：捡料 → 换工事
	if s.day_phase == "day" or s.day_phase == "dusk":
		if _do_scavenge(s, me):
			return

	var near := Vector2.ZERO
	var best := 9999.0
	for z in s.zombies:
		if z["dead"]:
			continue
		var d := Vector2(z["x"], z["y"]).distance_to(me)
		if d < best:
			best = d
			near = Vector2(z["x"], z["y"])

	s.want_reload = false
	s.want_dash = false

	if near == Vector2.ZERO:
		s.aim = me + Vector2(5.0, 0.0)
		s.move_in = Vector2.ZERO
		s.want_fire = false
		_last_me = me
		return

	# 每 0.25 秒偏一次，幅度约 0.5 格
	_aim_t -= dt
	if _aim_t <= 0.0:
		_aim_t = 0.25
		_aim_off = Vector2(_rng.randf_range(-0.5, 0.5), _rng.randf_range(-0.5, 0.5))
	s.aim = near + _aim_off

	var to := (near - me).normalized()
	var wd: Dictionary = s.wdef.get(String(s.player["wep"]), {})
	var melee := String(wd.get("kind", "")) == "melee"
	var move := Vector2.ZERO
	if melee:
		# 退着砍，不往里钻
		var reach := float(wd.get("range", 2.9))
		if best > reach * 0.62:
			move = to
		elif best < reach * 0.34:
			move = -to
		else:
			move = to.orthogonal()
		s.want_fire = best < reach * 0.95
	elif best > 7.0:
		move = to
		s.want_fire = best < 13.0
	elif best < 4.5:
		move = -to
		s.want_fire = best < 13.0
	else:
		move = to.orthogonal()
		s.want_fire = best < 13.0
	s.want_reload = (not melee) and int(s.player["mag"]) <= 0

	# 卡住了就临时拐一下弯。60fps 下一格正常走 0.09，超过 0.012 基本就是顶着墙。
	if me.distance_to(_last_me) < 0.012:
		_stuck_t += dt
	else:
		_stuck_t = 0.0
	_last_me = me
	if _stuck_t > 0.35:
		_avoid_t = 0.5
		_avoid = to.orthogonal() * (1.0 if _rng.randf() < 0.5 else -1.0)
		_stuck_t = 0.0
	if _avoid_t > 0.0:
		_avoid_t -= dt
		move = _avoid

	s.move_in = move


## 这个料堆还在吗（机器人目标粘着用）
func _res_alive(s: Sim, p: Vector2) -> bool:
	for n in s.res_nodes:
		var nd: Dictionary = n
		if Vector2(nd["x"], nd["y"]).distance_to(p) < 0.5:
			return true
	return false


## 营地里一共有多少格能建
func _zone_cells(s: Sim) -> int:
	var n := 0
	for gx in range(1, s.map_w - 1):
		for gy in range(1, s.map_h - 1):
			if s.can_place(gx, gy):
				n += 1
	return n


## 从 a 到 b 能不能直着走过去。机器人不会绕路 —— 隔着墙它就永远过不去。
func _reachable(s: Sim, a: Vector2, b: Vector2i) -> bool:
	var dst := Vector2(b.x + 0.5, b.y + 0.5)
	var dist := a.distance_to(dst)
	if dist < 0.6:
		return true
	var steps := int(ceil(dist * 2.0))
	for k in range(steps + 1):
		var p := a.lerp(dst, float(k) / float(steps))
		var gx := int(floor(p.x))
		var gy := int(floor(p.y))
		if gx < 0 or gy < 0 or gx >= s.map_w or gy >= s.map_h:
			return false
		if not s._walkable(gx, gy):
			return false
	return true


## 营地里一共有多少格能建
func _zone_cells_in(s: Sim, indoors: bool) -> int:
	var n := 0
	for gx in range(1, s.map_w - 1):
		for gy in range(1, s.map_h - 1):
			if s.can_place_in(gx, gy, indoors):
				n += 1
	return n


## 营地边上找一格能建的地方。优先围成圈 —— 挨着已有工事的不选，
## 不然全堆成一坨，那不叫墙。
func _free_cell_near(s: Sim) -> Vector2i:
	var c := s.camp
	var me := s.player_pos()
	var best := Vector2i(-1, -1)
	var best_d := 1e20
	# 只扫营地周围那一圈，别扫整张地图
	var g0x := int(floor(c.x - 5.0)) - 1
	var g0y := int(floor(c.y - 5.0)) - 1
	var g1x := int(ceil(c.x + 5.0)) + 1
	var g1y := int(ceil(c.y + 5.0)) + 1
	for gx in range(maxi(1, g0x), mini(s.map_w - 1, g1x)):
		for gy in range(maxi(1, g0y), mini(s.map_h - 1, g1y)):
			# 只建室外的。机器人不会进屋，屋里它进不去也守不了。
			if not s.can_place_in(gx, gy, false):
				continue
			# 得直着走得到 —— 隔着土房的地方不作数
			if not _reachable(s, me, Vector2i(gx, gy)):
				continue
			# 别选太远的。建完之后那格自己就挡路了，走过去会撞上，
			# 于是「守着工地」变成「永远撞在工地上」—— 机器人就死锁了。
			if Vector2(gx + 0.5, gy + 0.5).distance_to(me) > 6.0:
				continue
			var d := Vector2(gx + 0.5, gy + 0.5).distance_to(c)
			if d < 2.0 or d > 4.2:
				continue
			if d < best_d:
				best_d = d
				best = Vector2i(gx, gy)
	return best


## 白天采集 / 建造。返回 true 表示这一帧交给了建造逻辑。
func _do_scavenge(s: Sim, me: Vector2) -> bool:
	# 地上的武器优先 —— 天亮扔下的那把，错过就得再等一天
	var wt := Vector2.ZERO
	var wbest := 9999.0
	for pk in s.pickups:
		if String(pk["kind"]) != "wep":
			continue
		var p := Vector2(pk["x"], pk["y"])
		var d := p.distance_to(me)
		if d < wbest:
			wbest = d
			wt = p
	if wt != Vector2.ZERO:
		s.aim = wt
		var nw := s.nav_dir(me, wt, DT)
		s.move_in = nw.normalized() if nw.length() > 0.01 else Vector2.ZERO
		s.want_fire = false
		s.want_reload = false
		s.want_dash = false
		return true

	# 手上有个工地：守着它，走远了就停工
	if not s.sites.is_empty():
		var st: Dictionary = s.sites[0]
		var sp := Vector2(float(st["x"]) + 0.5, float(st["y"]) + 0.5)
		var keep := float(s.tune["build"].get("build_radius", 3.2)) * 0.6
		if sp.distance_to(me) > keep:
			var nd2 := s.nav_dir(me, sp, DT)
			s.move_in = nd2.normalized() if nd2.length() > 0.01 else Vector2.ZERO
		else:
			s.move_in = Vector2.ZERO
		s.aim = sp
		s.want_fire = false
		s.want_reload = false
		s.want_dash = false
		return true

	# 有料就把料换成工事
	if _built_seen < 8:
		var wood := int(s.res_stocks.get("wood", 0))
		var scrap := int(s.res_stocks.get("scrap", 0))
		var want_id := ""
		if wood >= 3 and scrap >= 2:
			want_id = "barricade"
		elif wood >= 2:
			want_id = "spike"
		elif wood >= 2 and scrap >= 3:
			want_id = "trap"
		elif wood >= 2 and scrap >= 2:
			want_id = "brazier"
		if want_id != "":
			var cell := _free_cell_near(s)
			if cell.x >= 0 and s.build_at(cell.x, cell.y, want_id):
				_built_seen += 1
				s.aim = me + Vector2(4.0, 0.0)
				s.move_in = Vector2.ZERO
				s.want_fire = false
				return true

	# 再去捡料。先捡最缺的那种，不然会出现「一堆废铁，没木头」
	# 只挑**直着走得到**的料堆 —— 机器人不会绕路，
	# 挑一个隔着一堵土墙的料堆，它就站在墙根发一晚上呆。
	#
	# 目标**粘住**：选定了就追它。换个目标就意味着导航图要重铺一遍，
	# 每帧都改主意会把自检拖死。
	var tgt := _tgt_res
	if tgt == Vector2.ZERO or not _res_alive(s, tgt) or _tgt_t > 15.0:
		# 追了 15 秒还没到 —— 这个料堆够不着，换一个。
		# （不设这个上限的话，机器人会死追一个隔着两堵墙的料堆，站一晚上。）
		_tgt_t = 0.0
		tgt = Vector2.ZERO
		var need_wood := int(s.res_stocks.get("wood", 0)) < int(s.res_stocks.get("scrap", 0))
		var best := 9999.0
		for n in s.res_nodes:
			var nd: Dictionary = n
			var kind := String(nd["kind"])
			if need_wood and kind != "wood":
				continue
			var cell := Vector2i(int(floor(float(nd["x"]))), int(floor(float(nd["y"]))))
			if not _reachable(s, me, cell):
				continue
			var d := Vector2(nd["x"], nd["y"]).distance_to(me)
			if d < best:
				best = d
				tgt = Vector2(nd["x"], nd["y"])
		if tgt == Vector2.ZERO:
			# 缺的那种捡完了，就把另一种也捡上
			for n2 in s.res_nodes:
				var nd2: Dictionary = n2
				var cell2 := Vector2i(int(floor(float(nd2["x"]))), int(floor(float(nd2["y"]))))
				if not _reachable(s, me, cell2):
					continue
				var d2 := Vector2(nd2["x"], nd2["y"]).distance_to(me)
				if d2 < best:
					best = d2
					tgt = Vector2(nd2["x"], nd2["y"])
		if tgt == Vector2.ZERO:
			# 一个都够不到 —— 那就朝最近的一个走。走不到也比站着强，
			# 撞墙的时候它会侧移，说不定就绕过去了。
			for n3 in s.res_nodes:
				var nd3: Dictionary = n3
				var d3 := Vector2(nd3["x"], nd3["y"]).distance_to(me)
				if d3 < best:
					best = d3
					tgt = Vector2(nd3["x"], nd3["y"])
		_tgt_res = tgt
	_tgt_t += DT
	if tgt == Vector2.ZERO:
		s.move_in = Vector2.ZERO
		s.aim = me + Vector2(4.0, 0.0)
		s.want_fire = false
		return true

	var nd := s.nav_dir(me, tgt, DT)
	s.move_in = nd.normalized() if nd.length() > 0.01 else Vector2.ZERO
	s.aim = tgt
	s.want_fire = false
	s.want_reload = false
	s.want_dash = false
	if me.distance_to(_last_me) < 0.012:
		_stuck_t += DT
	else:
		_stuck_t = 0.0
	_last_me = me
	if _stuck_t > 0.35:
		_avoid_t = 0.5
		_avoid = nd.orthogonal() * (1.0 if _rng.randf() < 0.5 else -1.0)
		_stuck_t = 0.0
	if _avoid_t > 0.0:
		_avoid_t -= DT
		s.move_in = _avoid
	return true
