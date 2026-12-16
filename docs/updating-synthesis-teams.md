# 维护合成助手的毕业队伍

在仓库根目录使用 Python 3。游戏只读随包生成的 Lua 数据，打开菜单和按 F6 均不访问攻略网站。

## 1. 检查来源

```powershell
python -X utf8 -B tools/check_team_sources.py --baseline data/synthesis_sources.json
python -X utf8 -B tools/check_team_sources.py --team daily --team twincast
python -X utf8 -B tools/check_team_sources.py --baseline data/synthesis_sources.json --json > build/team-review.json
```

检查器按网址去重，读取站点更新日并比较正文和图片替代文字的 SHA-256。退出码 0 表示未发现更新，1 表示有页面需要复核，2 表示配置、访问或解析存在问题。日期按来源网站当地时间记录。发布日期、广告或文字微调都可能引起变化。图片内容单独变化也可能检测不到。核对原文的主队、后备、体型和技能之后再更新记录。

## 2. 准备队伍

[队伍数据](../data/synthesis_teams.json) 是配置源。以 twincast 或 buon 为模板，复制完整队伍至 build/team-patch.json。外层保留 `{"version": 1, "teams": [...]}`。可一次放多支。

| 字段 | 填写方式 |
| --- | --- |
| id | 稳定的小写英文字母，收藏按此识别。新打法使用新 ID。同 ID 将替换这一支的完整记录。 |
| mode、magic | coop、pve、pvp 选一项。法师筛选另设 magic 为 true。 |
| guide、checked | GameWith、Game8 或已允许的 ggene 攻略地址，以及最近人工核对日 YYYY-MM-DD。 |
| adapted | 原文只给核心技能、其他技能或成员由助手补配时填 true。 |
| title、tip | 新队伍提供 zh-Hans、zh-Hant、en、ja、ko、de、fr、es、it 文案。tip 可用 {1} 代表一号成员，{a216} 代表对应招式名。旧队伍沿用原翻译时需保持对应的技能和顺序。 |
| members | 按出战顺序列出。S 占一格，L 占两格，合计四格。 |
| species、size、skills | 使用 [本地名称表](../mods/SynthesisAssist/Scripts/local_names.lua) 的日文键，size 为 S 或 L，每只填写三棵不同技能树。 |
| focus | hp、mp、atk、def、agi、wis 之一，决定血统目标和性格书建议。攻略中为了自动行动选择的性格可能与主属性上限不同。 |
| role | [现有入队理由](../mods/SynthesisAssist/Scripts/team_roles.lua) 的函数名或九语文案。 |
| crown、traits、bossTrait | 饰品代号和两个可打造特性 ID。首领系别需临场选择时可另设 bossTrait。饰品只做提示。 |

## 3. 预览、写入和验证

```powershell
python -X utf8 -B tools/synthesis_teams.py import-json build/team-patch.json
python -X utf8 -B tools/synthesis_teams.py import-json build/team-patch.json --write
python -X utf8 -B tools/synthesis_teams.py check
python -B -m unittest discover -s tests -p "test_team*.py"
python -B -m unittest discover -s tests -p test_build_teams.py
```

第一次仅打印差异。确认后加 `--write` 更新记录和 [离线表](../mods/SynthesisAssist/Scripts/team_catalog.lua)，其他队伍及玩家存档不受影响。直接编辑 JSON 后用 `python -B tools/synthesis_teams.py build` 重建。新增阵容后核对模式筛选数量、技能来源、队名宽度、手柄顺序及说明书。完成所有页面的复核后，才可用成功的完整报告更新 [比对基准](../data/synthesis_sources.json)。单队报告或联网失败时保留原基准。

新域名或路径需要同时维护检查器 GUIDE 和游戏内 [地址校验](../mods/SynthesisAssist/Scripts/team_guide.lua)。网页只提供资料，禁止将网页脚本写入模组。打包使用 `python -B tools/package.py --mod SynthesisAssist`。
