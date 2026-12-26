# Long Night — 长夜 · 末日求生

Top-down apocalypse survival game built with Godot 4.7. Scavenge and build walls by day, hold the line at night; a flashlight is your only light and bullets your only life. Zero art assets — characters and scenery are procedurally modelled in code.

**Tech stack:** Godot 4.7, GDScript

**Quick start:** Open `godot_demo/` in Godot 4.7 and press F5.

---

俯视角末日求生游戏，Godot 4.7 工程。白天出去捡料砌墙，晚上守着墙熬到天亮——手电是唯一的光，子弹是唯一的命。

零美术资源：人物与场景全部程序化建模，调参在 `godot_demo/data/tune.json`。`sim.gd` 是纯模拟（不碰节点），`main.gd` 只负责渲染。

## 怎么跑

- 用 Godot 4.7 编辑器打开 `godot_demo/` 目录，按 F5；或
- Windows 双击 `godot_demo/启动.bat`（需先把 bat 里 `GODOT=` 改成你机器上 Godot 的路径）。

操作：WASD/方向键移动，鼠标瞄准，左键开枪，R 换弹，Shift 冲刺，滚轮缩放，Q/E 转视角，B 建造，P 暂停，M 静音。

## 昼夜循环

白天捡料建造 → 黄昏未捡的料作废 → 夜里尸潮涌入 → 黎明晨光清场 → 天亮补给落地。撑到天亮就算赢。当前默认 `cycle.night_enabled=false`（无尽白天），改回 `true` 即切回完整昼夜。

## 目录

- `godot_demo/` — 游戏本体（main.gd 渲染 / sim.gd 模拟 / tools/ 自测与探针）
- `tools/house-editor/` — 配套房子蓝图编辑器（独立 Godot 工程）

## License

MIT