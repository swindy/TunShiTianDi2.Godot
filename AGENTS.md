# AGENTS.md

《吞食天地 II · 诸葛孔明传》HD-2D 复刻：Godot **4.8 stable 标准版**、纯 GDScript（无 C#、无 Autoload、无 CI、无第三方测试框架）。人类文档见 `README.md` 和 `docs/BUILD.md`（命令冲突时以工程配置和脚本为准）。

## 本机环境与调用约定

- 本机 `PATH` 上**没有 `godot`，也没有可用的 `python`**（`python.exe` 只是 Microsoft Store 占位符，运行即报错）：
  - Godot 4.8 装在 `D:\Toolkit\Godot\`。命令行检查必须用 **`Godot_v4.8-stable_win64_console.exe`**（同目录不带 `_console` 的是 GUI 子系统程序，直接调用拿不到控制台输出）。
  - `tools/build_spec_tables.py`、`tools/build_windows.py` 需要 Python 3.11+，本机当前跑不了；不要反复尝试调用商店版 Python。验证 `data/spec` 用引擎内的 `check_spec_runtime.gd` 和 `check_resources.gd`；若因改 `army.gd`/`enemy_gear.gd` 触发哈希过期，按下文 `data/spec` 节的应急办法处理。
  - 通用环境要求：Godot 必须匹配 `4.8.stable`（`tools/resolve_godot.ps1` 用 `-Godot` 或 `$env:GODOT` 校验版本）。换机/新克隆先跑 `godot --headless --editor --import --path .`。
- Windows 下读取检查输出注意编码：`ProcessStartInfo` 重定向时把 `StandardOutputEncoding`/`StandardErrorEncoding` 设为 UTF-8；PowerShell 5.1 管道里 `2>&1` 会把 stderr 包成 `ErrorRecord` 并把中文标签变成乱码。判断成败用 ASCII 标记（见下节），别靠肉眼读管道里的中文报错。

## 入口与运行结构

- `project.godot` 的 `run/main_scene` 是 `game/launcher/start.tscn`（标题/序章外壳），后台线程预载后再移交真正的主场景 `game/main.tscn`（实例化 `game/maps.tscn`，挂 `game/main/maps.gd` 和 `game/main/front.gd`）。`README.md` 说的主场景是 `game/main.tscn`。
- `start.gd` 在 `--headless` 下跳过标题直接 `change_scene_to_file` 到 `main.tscn`。直接跑 `godot --headless --path .` 会进入游戏主循环不退出；冒烟测试加 `--quit-after 60`。
- 没有 Autoload 单例；`game/` 里只有 2 处 `class_name`，跨模块一律用路径常量 `preload("res://...")` / `load(...)`。新代码沿用此风格，别依赖全局类名缓存。
- `data/` 的 JSON 加载后常被原地修改，跨局/跨实例重读用 `ResourceLoader.CACHE_MODE_IGNORE`（见 `game_data.gd`、`spec_data.gd`），不要改成共享缓存后直接写。

## 测试与验证（大量反直觉陷阱）

检查脚本都在 `tools/` 下，`extends SceneTree`（或继承另一个 `check_*` 脚本）。**跑单个检查就是跑这一个脚本**（自包含主检查每个约 0.3–6 秒，无单条用例过滤，只有脚本自定义开关）：

```powershell
$godot = 'D:\Toolkit\Godot\Godot_v4.8-stable_win64_console.exe'
# 参数 -- 之后的内容才进 OS.get_cmdline_user_args()，脚本私有开关必须放在 -- 后
& $godot --headless --path . --script res://tools/battle/check_jp_orders.gd -- --jp-rev1
```

### 1. 退出码 0 + `0 failures` 也可能是假的

很多脚本继承 `check_chapter_two.gd` / `check_story_party.gd` 的 `run()`。子方法一旦抛 `SCRIPT ERROR`（如录像 JSON 缺失导致解析出 `null`），GDScript 只中止当前函数，父类 `run()` 仍可能继续执行到末尾并调用 `quit()`；若错误发生在顶层 `run()`/`_initialize()`，则进程根本不退出直到超时。因此退出码 0 或末尾的 `0 failures` 都不能单独证明整套用例跑完。

**通过标准必须同时满足**：退出码为 0，合并 stdout/stderr 中**不含** `SCRIPT ERROR`、`ERROR:`、`FAIL `，且汇总结尾的 `failures=`/`errors=` 为 0。`tools/build_windows.py` 也是额外搜日志里的 `ERROR:` 判失败。

### 2. 不要 glob 批量跑完所有 `tools/**/check_*.gd`

- 仍有 18 个 `.gd` 脚本直接引用 `build/fc2-run/`（另有继承它们的子脚本），读取外部 FC/日版模拟器录像（`source/`、`jp/...`）或往该目录写结果。这些录像**不进仓库、不分发**；本机 `build/fc2-run/` 只有零散 `.json`/`.jsonl` 输出文件，没有 `source/`、`jp/` 输入。缺录像的检查会报错或 `SCRIPT ERROR` 后挂死。
- **`tools/support/play_story.gd` 走图回放链有特殊前置条件**：它的分支脚本通过 `load_game(N)` 读取 `user://isolated_playthrough/` 存档和 `build/fc2-run/play/cpN.json`（必须先跑过上游完整走图才能生成）。上游默认从第 1 段跑当前会在第 5 段蔡瑁战（战斗组 26）战败（`FAIL defeat 26`），所以只有 `cp1~cp4` 存档可用；缺前置存档时下游报 `resume checkpoint N`。另外 `tools/battle/check_early_victory.gd` 必须传 `-- --case=<场景>`（如 `xu`），不传场景名必报 `unknown case`。
- `tools/benchmarks/` 是性能测量（部分要窗口和截图），不是回归检查；随仓库附带的离线输入/预期样本在 `tools/fixtures/`。
- **渲染、掌机布局、地图动画检查必须开窗口，不能加 `--headless`**：`tools/ui/check_handheld_view.gd` 在 `--headless` 下直接退出码 2（`Use a rendered window...`）。用 `godot --path . --script res://tools/ui/check_handheld_view.gd`（`-- --output=...` 存截图），跑完确认日志无 shader 编译/链接错误；测 Windows ANGLE/D3D11 材质分区（16 纹理单元限制）加 `--rendering-driver opengl3_angle`（详见 `docs/BUILD.md`）。

### 3. 战斗规则开关

默认敌方指令是本作 FC 规则 AI；日版 rev1 规则由 `-- --jp-rev1` 或环境变量 `FC2_BATTLE_RULES=jp-rev1` 开启（`game/battle/battle.gd` 的 `jp_orders`）。`check_jp_orders.gd` 不带 `-- --jp-rev1` 必失败（实测 13 处失败）。

### 4. 隔离测试存档，保护真实玩家进度

- `user://` 在 Windows 指向 `%APPDATA%\Godot\app_userdata\诸葛孔明传 · 地图预览`（`project.godot` 自定义目录）。
- `game/state/save_paths.gd`：编辑器/headless 用 `user://fc2/records`；**导出的 Windows 版**会优先用 `<exe目录>/fc2`（便携模式，并把 `user://` 旧档迁过去）。
- Godot 没有 `--user-data-dir` 参数。本机已实测有效的隔离方式：给 Godot 子进程设临时 `APPDATA` 环境变量（`user://` 随之落到临时目录），跑完删掉。**任何本机 Godot 调用都建议套上**：裸启动游戏、误漏 `--script` 参数、或不熟悉的检查都可能写入真实 `fc2/records/*.sav`、`collection.dat`（武将图鉴/最近记录）和 `fc2_menu.cfg`；测试在崩于中途时也不会执行末尾的 `records` 清理（如 `check_chapter_two.gd` 的 `chapter2_test_*` 目录）。PowerShell 函数参数名避免用 `$args`（与内置自动变量冲突，会拿到空字符串导致 Godot 漏收 `--script` 参数而裸启动）。

### 5. 干净工作区已实测全绿的自包含 headless 基线

每条命令前缀均为 `& $godot --headless --path . --script`（记得配合上面的临时 `APPDATA`）：

- `res://tools/check_resources.gd`、`res://tools/check_spec_runtime.gd`（BUILD.md 未列后者，改表后必跑）
- `res://tools/check_system.gd`、`res://tools/story/check_story_party.gd`
- `res://tools/check_chapter_one.gd` 至 `check_chapter_six.gd`（第四、五、六章可加 `-- --rift` 测无限信分支）
- `res://tools/check_time_rift.gd`（`-- --all-rosters` 跑完 8192 组合约 5 秒；`-- --hant` 查繁体）
- `res://tools/check_wu_campaign.gd`、`res://tools/check_battle_drops.gd`、`res://tools/check_special_gear.gd`
- `res://tools/check_march_assist.gd`、`res://tools/battle/check_victory_pose.gd`
- `res://tools/battle/check_damage_chain.gd`、`res://tools/battle/check_battle_modifiers.gd`
- `res://tools/ui/check_shop_repeat.gd`、`res://tools/ui/check_save_overwrite.gd`、`res://tools/ui/check_chinese.gd`

## `data/spec/` 生成表与源表的双向陷阱

运行时 `system`、`jp_items`、`jp_formations` 三张核心表由 `game/state/spec_data.gd` 从 **`data/spec/*.json`** 还原（分别接在 `game_data.gd`、`combat_items.gd`、`formation_rules.gd`），业务代码仍按 ROM 整数下标和原字段名（如 `enemyMagic`）访问。

`data/spec/` 下 16 个 JSON **全是 `tools/build_spec_tables.py` 的生成物**，来源是：
`data/system.json`、`data/battle/jp_items.json`、`data/battle/jp_formations.json`、`game/state/enemy_gear.gd`（解析 `const ITEMS`），以及 `game/state/army.gd`（复刻道具常量镜像写在 `build_spec_tables.py` 内，未自动解析）。

- 只改 `data/system.json` / `jp_items.json` / `jp_formations.json`：**运行时完全不变**，且 `check_spec_runtime.gd` 失败。正确做法：改源表后运行 `python tools/build_spec_tables.py`（`--check` 只校验不写盘）。
- 直接手改 `data/spec/*.json`：`build_spec_tables.py --check` 报不同步，下次运行生成脚本会被覆盖。改数值应改源表再生成。
- **改动 `game/state/army.gd` 或 `enemy_gear.gd` 的任意字节（哪怕只改注释或无关逻辑）**：都会使 `data/spec/manifest.json` `sources` 中的 SHA-256 过期，`check_resources.gd` 报 `规范化表与源表不同步`。标准修法是重跑 `python tools/build_spec_tables.py` 刷新。`army.gd` 本身不被脚本解析（只镜像常量 + 哈希整个文件）：本机无 Python 时，若确认没动镜像的复刻道具常量，只需用 `(Get-FileHash -Algorithm SHA256 game/state/army.gd).Hash.ToLower()` 同步更新 `manifest.json` 里对应的 `sources` 值即可（与生成器输出一致）；`enemy_gear.gd` 的 `const ITEMS` 变了则仍需生成脚本同步 `items.json`。
- `tools/spec_editor.html` 是离线单文件编辑器，内嵌 `<script id="seed-data">` 存了 16 张表的独立快照（当前与磁盘一致，**生成脚本不会更新它**）。界面编辑只在内存里，需导出 JSON 手动写回；手动写回 `data/spec` 会与生成源脱钩。改了 `data/spec` 若要编辑器保持最新，需同步替换其中的 `seed-data`。

## 剧情、存档与文本约定

- **第 2～6 章逻辑在 `.gd` 不在同名 JSON**：运行时流程由 `game/story/chapter_two.gd`…`chapter_six.gd` 和 `campaign_runtime.gd` 驱动。`data/story/chapter_two.json`…`chapter_six.json` **不被 `game/` 加载**（仅 `chapter_one.json` 经 `GameData` 加载），只有个别工具脚本（`check_battles.gd`、`check_joins.gd`）拿它们当参考表。改它们不会改变游戏流程。运行时剧情表在 `data/story/story_pages.json`、`story_choices.json`、`story_gifts.json`、`field_events.json` 和 `data/dialogue/*.json`。
- **`Step` 枚举只能追加**：`chapter_*.gd` 的 `enum Step` 数值直接写入存档 `flags.chapter_N`（`chapter_two.gd` 注释明确警告插入会使后续存档全部错位）。禁止插入或重排成员；改存档结构同步看 `game/state/save_migration.gd`、`game/state/records.gd` 并跑 `check_chapter_*`。
- **自定义规则：军师不影响出战位置**：`game/state/deployment.gd` 的 `battle_ids()` 按行军 `s.order` 取前 5 名健在非夫人武将，取消了日版 `$96A2` 把军师挪到队尾的逻辑（军师只影响谋略池、计策表、AI 权重）。不要把它“修回”原版行为；对照日版录像时部分出阵差异是有意的（见 `deployment.gd` 注释与提交 `e39c99f`）。同理提交 `379c242` 起重复布当前阵型不再扣点或刷新时长，`tools/fixtures/combat-scenes.json` 中旧的重复刷静寂阵样本（`veil-renew`/`veil-short`）已移除。
- **驻场对白规则是 S 表达式 DSL**：`data/dialogue/resident_dialogue.json` 的 `rules` 由 `game/story/resident_dialogue.gd` 的 `value()`/`apply_rule()` 解释（`["ram", 地址]`、`["event", 事件号]`、`"&"` 等；首元素为字符串的条件分支节点按 `value(rule[1])` 真假取 `rule[2]` 或 `rule[3]`，其余为 `[槽位, 写入方式, 值表达式]` 写入列表）。对白键多为 ROM 十六进制字符串，`REPEAT`（`0x1000`）与对白编号打包在同一整数里。改规则前先读 `value()`/`apply_rule()`，别猜 JSON 语法。
- **简繁只在显示层转换**：数据、事件比较、存档用原始文本（数据主体为简体，如 `刘备`；少量 ROM 字形由 `hans` 规则归一）。`game/ui/chinese.gd` 的 `display()` 在显示前按 `data/ui/chinese.json` 整句转换，并切换 `pixel_hans.ttf` / `pixel_hant.ttf`。不要预先转换后存入存档或参与比较；`game/state/officer_names.gd` 另行补全行首说话人姓氏。改文本/字库后跑 `tools/ui/check_chinese.gd`。

## 资源导入、`.gdignore` 与导出边界

- `tools/`、`docs/`、`licenses/` 含 `.gdignore`，Godot 不导入其资源也不注册其中类。导出 `exclude_filter` 排除 `tools/*`、`docs/*`、`build/*`、`fc2/*`，且 `check_resources.gd` 断言导出 PCK 内**不存在**这些目录。
  - 因此 **`game/` 运行时代码禁止 `preload` 或静态依赖 `res://tools/`**。唯一现有用法是 `maps.gd` 对编辑器 `--audit`/`--weather`/`--layers` 等开发模式用字符串动态 `load(AUDIT_TOOL)`（`--maps` 参数可跳过标题直接进地图预览）。
  - 在 `game/` 引用工具脚本或新增开发开关时，导出后 `load()` 为 `null` 必须能安全跳过。
- 提交资源改动必须连同同名 `.import` 一起提交，并保留 `.gd`/`.gdshader` 的 `.uid`；`.godot/` 是本地缓存。`.gitattributes` 强制 `eol=lf`，并把 `.chr/.fire/.scenery/.scroll/.slope/.tactics/.tags` 标为 binary——不要让 Windows CRLF 改写文本哈希，也不要把这些二进制当文本格式化。
- 非标准扩展名二进制（`.scenery/.slope/.tags/.scroll/.chr/.fire/.tactics`）和 `data/spec/*.json` 靠 `export_presets.cfg` 两个预设的 `include_filter` 才会打进 PCK。新增这类数据文件类型时两个预设都要加。
- **地图贴图必须按 `Image` 导入**：`assets/maps/` 中被 `data/maps/index.json` 的 `grid`/`tiles`/`layers`/`cycle` 引用的图，`.import` 必须是 `type="Image"`（运行时直接读像素，地形通道存编号，**透明像素的 RGB 也要保留**）。`check_resources.gd` 还拒绝 `assets/maps/` 下未被 `index.json` 或 `map_view.gd` 的 `RIMS` 引用的新图（`overrides/` 除外）。
- **音频双版本与循环点**：`check_resources.gd` 要求 `data/audio/bgm.json` 里每条曲目的 `loop`、`samples` 与 `assets/audio/bgm/` 及 `assets/audio/bgm/enhanced/` **两处** `.ogg` 的 `.import` 循环设置、长度同时吻合；`sfx.json` 中每个音效 id 在 `assets/audio/sfx/` 和 `enhanced/` 下都必须存在。替换 Ogg 时三处（两份 `.import` + `bgm.json`）一起改。
- **版本号联动**：发版升版本要同步 `project.godot` 的 `config/version` 与 `export_presets.cfg` 两个预设的 `name`、`version/code`、`version/name`、文件版本/产品名等。`build_windows.py` 用 `project.godot` 版本拼出预设名 `Windows {VERSION}` 和产物名；`build_android.ps1` 读 `export_presets.cfg` 的 `version/name`。

## 打包与许可文件

- **Windows**：命令行直接 `--export-release` 前先创建 `build/` 目录（PCK 与 EXE 同名，`embed_pck=false`，分发必须两个一起给）。正式打包用 `python tools/build_windows.py --godot <godot路径> [--candidate]`（需 Python 3.11+ 和已安装的同版本导出模板）。脚本在干净临时目录导出并从独立目录挂载 PCK 跑 `check_resources.gd`，能抓出“漏进 PCK 但靠工程目录 `FileAccess` 兜底读到”的文件；输出在 `build/发布/`（`--candidate` 在 `build/candidate/`），只替换白名单文件，不清空目录。
- **Android**：`./tools/build_android.ps1 -Godot ... -Sdk ... -Jdk ...` 需要 OpenJDK、Build Tools **36.1.0**、匹配导出模板以及用户目录已有的密钥（`%USERPROFILE%\.android\TunShiTianDi2\release.p12` + DPAPI 口令文件）。**绝不随意加 `-CreateSigningKey`**（仅限首次自建应用且无密钥时；有密钥时脚本会报错拒绝），不要把密钥或口令提交进仓库。编辑器直接导出的未签名 APK 不能安装。
- 打包脚本把 `THIRD_PARTY.md`、`LICENSE`、`licenses/*.txt` 和 `assets/fonts/pixel-sources.txt` 原样拼进发行包的 `第三方声明.txt` / `字体许可.txt`：增删第三方字体或库时同步维护这些清单文件（代码本身为 0BSD，素材/字库/音乐权利见 `THIRD_PARTY.md`）。
