# 不思议迷宫 · Steam 版 Mods

**[下载 v0.7.0](https://github.com/Utosa/Gumballs-Dungeons-Steam-Mods/releases/tag/v0.7.0)**　Windows · Steam 版 · App 3112010 · Build 25202915

**Equipment Swapper 是个自动换装 Mod。** 买东西、升级称号时，帮你换上省探索点的装备。下楼想穿魔法书也行。你先配好，用完它再帮你换回来。

目前只开放 **A · Equipment Swapper**。B · Dungeon Touch 还在开发，C 是预留位置。两项都不能勾选，安装包里也没有对应脚本。

## 第一次用

1. 退出游戏，备份存档。下载发布页里的 **`Gumballs_Loader-v0.7.0.zip`**，别选 Source code。用 PowerShell 的 `Get-FileHash .\Gumballs_Loader-v0.7.0.zip` 可与同页的 `.sha256` 核对。
2. 解压，把整个 `Gumballs_Loader` 文件夹放在 `slime.exe` 旁。已有同名文件夹就先移走备份，别混装。
3. 登录 Steam，打开 `Gumballs_Loader\Loader.exe`，勾选 A，直接点「保存并直启游戏」。启动前会自动检查。**「仅检查」是可选项**，想先看检查结果、暂时不启动游戏时再点。无需改 Steam 启动选项，也不用再点一次库里的「开始」。
4. 进迷宫，打开 **齿轮 → 系统设置 → 自动换装设置**。新装时三个场景都关着。选想用的场景，添加装备、拖动排序，勾上「启用」。

## 怎么配

| 场景 | 什么时候换 | 可以先试试 |
| --- | --- | --- |
| 商店 | 进店报价前换，退出商店再换回。只看不买也会换 | 默认填了贵族丝带、礼仪戒指、天鹅绒斗篷和打折卡，可以自己删改 |
| 下楼 | 手动点支持的普通门或 Boss 门，过层后换回 | 把想用的魔法书放到法宝栏，常用的排前面 |
| 称号 | 打开人物属性或称号主窗就换，退出主窗再换回 | 试试贵族套装和冒险家竖琴 |

「能穿就穿」会保留缺件的原槽位。「整套才穿」要求每个配过的槽位都有可用装备。Mod 按你排的顺序选，实际能省多少看游戏结算。

商店里只要还有能用探索点买的商品，混合货架也会换装。看详情、取消、继续买都保持这套。纯物品兑换和售空的店跳过。买什么、买不买都由你决定。

## 从旧单独版迁移

先把 Steam 启动选项里旧的 `GASLaunch.exe … %command%` 恢复成装 Mod 前的值，原来为空就清空。保留[旧版](https://github.com/Utosa/Gumballs-Dungeons-Steam-Equipment-Swapper)目录作备份。

想沿用配装，把旧的 `loadout.txt` 和 `title.txt` **复制**到新目录的 `import-copy`，启动游戏前点「导入配置副本」。已有配置会跳过，旧开关跟着导入，商店仍需单独开启。新配置保存在 `config/A`。

## 停用与反馈

退出游戏后，直接从 Steam 正常启动即可停用。卸载前先备份配装，再移走 `Gumballs_Loader`。这不会回滚存档。

穿脱会触发游戏自身的装备效果。换回原装也补不回卸装时损失的生命、魔法等数值。遇到恢复警告或异常退出，请先检查装备和背包。游戏更新后检查失败，请先停用。反馈时请写明游戏版本、所在迷宫、店名和复现步骤，贴日志前请删掉个人信息。

商店换装已在开发版实机验证进店、购买和离店。公开包做了离线检查。特殊商店、异常退出和长期存档仍需更多实测。

本项目由玩家制作，与游戏开发商、发行商及 Valve 无隶属关系。请先确认游戏规则及 [Steam 订户协议](https://store.steampowered.com/subscriber_agreement/)允许再使用或分发。联网、云同步与账号影响未经验证。游戏名称和资源归各自权利人所有。

## 自行构建

在 Windows 上用 PowerShell 打开仓库根目录，运行 `.\build.ps1`。需要 .NET Framework 4.x 自带的 C# 编译器。将生成的 `Loader.exe` 和同一版本的 `entry` 目录一起放进游戏旁的 `Gumballs_Loader`。构建时会把游戏文件与脚本校验清单嵌入启动器。源码仓库不含游戏文件。

## 为什么选 MIT No Claude

我希望大家都能用 AI 研究和训练自己的模型。我反对 Anthropic [宣布从下一代 Opus 起限制用户用它研究大语言模型预训练](https://www.anthropic.com/news/expanding-safeguards-ai-research)。所以这次我选择了 **MIT No Claude**。

本仓新增内容采用 [MITNC-1.0](LICENSE)（[许可证原文](https://github.com/the-shop/mitnc/blob/main/versions/MITNC-1.0/LICENSE)）。源码公开，许可对 Anthropic 等主体有限制。独立开发者为自己的项目选工具，请参看第 2(c) 条。沿用的旧版代码保留[原 MIT 声明](LICENSE-MIT.txt)。旧版的授权不变。

开发、测试和文档使用了 ChatGPT / Codex 辅助。
