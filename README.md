# 点读包转换

在 macOS 和 Windows 上离线转换点读包。选择源文件和目标格式，即可把支持的正文点读码、MP3 和播放顺序导出给另一种点读笔。也可以先保存为通用中间包 `.penpkg`，再为不同的笔分别导出。

## 下载安装

| 设备 | 解压后打开 | 最新版下载 |
| --- | --- | --- |
| macOS 14 或更新版本，Apple 芯片或 Intel | 点读包转换.app | [macOS 通用版 ZIP](https://github.com/Thregren/reading-pen-converter/releases/latest/download/ReadingPenConverter-macOS-universal.zip) |
| 64 位 Windows，Intel 或 AMD | ReadingPenConverter.exe | [Windows x64 ZIP](https://github.com/Thregren/reading-pen-converter/releases/latest/download/ReadingPenConverter-windows-x64.zip) |
| Windows on Arm | ReadingPenConverter.exe | [Windows ARM64 ZIP](https://github.com/Thregren/reading-pen-converter/releases/latest/download/ReadingPenConverter-windows-arm64.zip) |

Windows 请完整解压 ZIP，运行库和内置模板与程序放在一起。macOS 应用使用本地临时签名，尚未经过 Apple 公证。发布页提供版本说明和 SHA-256 校验值。[查看最新 Release](https://github.com/Thregren/reading-pen-converter/releases/latest)

## 跨品牌转换

1. 点击「跨品牌转换…」，选择源点读包。源格式默认自动识别，也可手动指定，例如区分小猴 BNL 和毛毛虫 BNL。
2. 选择目标格式。如果面板提示选择模板，请提供与目标笔兼容的原包。写出毛毛虫 BNL 和 BNF v11 时可以直接使用内置模板。
3. 如果目标笔读到的码值不同，展开「转换选项」导入实测码表，也可按需指定封面码或书号。点击「转换并保存…」，选择新文件名。结果旁的 `.conversion.json` 会列出输出点位数、音轨数和播放行为的变化。

只转换一次时，程序在内存中完成中间转换。要为多支笔导出同一本书，可先将目标设为 `.penpkg`。下次将它选作源文件，即可更换目标格式或码表。中间包可保存点读码、封面码、音频、播放顺序、书号和已识别的源格式限制。

在两端都可将单个 `.nob`、`.gmv`、`.dar` 或 `.penpkg` 等文件直接拖入主窗口。macOS 还可按 `⌘O` 选择文件或文件夹。单独拖入 BNF 或 BNL 时，应用会自动选择转换方向。要自行指定目标，请从「跨品牌转换…」选择它们。

### 支持的格式与模板

| 格式 | 可导入的内容 | 写出条件 |
| --- | --- | --- |
| 毛毛虫 BNL | v103 模式 2 的普通音频点及播放列表 | 兼容的 BNL 模板 |
| BNF v10 | 已验证低位码布局的普通音频点及播放列表 | 原生 v10 低位码模板，1–99997 正文码，顺序播放 |
| BNF v11 | 普通音频点，含顺序、轮换和已识别的随机模式 | 已验证的 v11 单组模板，点读码至少为 100000 |
| 小蝌蚪 A8S NOB | V3 普通音频点及封面，含常见顺序、轮换和部分旧版固件附带的加密短索引包 | 已知的开书点读码，安装时保留同码的数字文件名 |
| 小蝌蚪 T6 NOD | V1 普通内容点，每码最多四段主音轨 | 同机型原生普通点读 NOD 模板，可用书号 |
| 开放 NOD | 实验性 V1 开书模式，每码一段音频 | 已知封面点读码和本地书号 |
| 宝宝巴士 GMV | 可校验音频的模式 0 和 1 普通点读 | 同机型原生 GMV 模板和可用书号。读入时也可指定源模板 |
| 小猴皮皮 BNL / BXL | 已验证的 Ver03 连续正文码、单段 MP3，另保留完整原包 | 原包可切换 BNL / BXL 模式。重建正文使用已验证的 Ver03 模板、连续码及每码一段 MP3 |
| 小达人 DAB v2 / v3 | 正文索引、MP3、已确认的封面码及 v3 双音轨轮换 | 需要已知的封面码及 1–56000 的正文码。v2 每码单段，v3 每码两槽轮换 |
| 小达人 DAR 普通安装包 | 已识别的正文和原包 | 用目标笔的已安装模板替换正文，支持 DAB v2/v3 结构及已重定位的 UNB v2 结构 |
| 小达人 DAS 智能安装包 | 已识别的正文、封面及原包 | 用目标笔的已安装模板替换音频，支持 DAB v2/v3 和 UNB v2 结构 |
| 小达人 UNB 普通 v2 | 已识别的正文和原包 | 用原厂制作工具生成的普通 v2 模板重建正文码表。每码一段或两段轮换 |

转换默认拦截已识别的行为损失。确认可以接受时，勾选「允许降级」或使用 `--allow-lossy`。封面改为普通点、轮换改为顺序及超出音频槽后的无重编码拼接都会写入 `.conversion.json`。要在 A8S 保留已支持的 BNL 游戏和听写，请使用原有游戏制包入口。

异品牌笔可能把同一纸面读成不同的编号。已经实测两个编号时，可导入 `{"原码": 目标码}` 格式的 JSON，例如 `{"40000001": 53000001}`。码表里的数值要用十进制。文件回读覆盖点位与音频，纸面识别和设备登记需要实体笔确认。

### 小猴皮皮的正文与原包

小猴原包导入时，已解出的正文可导往其他品牌。中间包仍保留原生正文，音频和码位未改时可以无损写回 BNL/BXL。修改过的中间包会走模板制包并回读核对码和音频。没有独立封面字段的小猴布局会把指定封面码保留为普通音频点，需要显式允许降级。

### 小达人的 DAB、DAR、DAS 与 UNB

小达人已确认的引导音频、无码封面及部分 UNB 附加音轨也可保存在中间包。跨品牌导出使用已匹配点读码的音轨。智能 DAB v2/v3 是供麦芽客户端安装的制包文件。v3 会在原本只有一段音频的点位上为两槽写入同一段。小猴样本的点读码超过小达人的范围，导出 DAB 时需提供小达人实际读到的码。[小达人安装格式参考](https://github.com/kings0527/talking-pen-toolkit)

- **从其他品牌写出 DAR 或 DAS**。选择从目标笔取得的同格式已安装包作模板。用 `inspect-package` 查看模板的有效码位，源书正文须与这些点位一一对应，必要时导入目标笔实测码表。输出沿用模板的开书设置、安装槽位、引导音频及无码封面。双槽点位只有一段音频时会写入两次，超出槽数的音轨拼接需要明确允许降级。DAB 结构的 DAS 也可替换已映射的封面音频。上笔验证前请备份该槽的原包。
- **从其他品牌写出 UNB**。使用原厂制作工具生成的普通 UNB v2 模板。可重建 1–65535 的稀疏正文码表，最多 50000 条音频描述。采用默认开书码的模板要求最小正文码为 25001。输出沿用模板的无码封面音频，源书的封面码可在允许降级后写为普通点位。
- **原样恢复 DAR、DAS 或 UNB**。先把原包导出为 `.penpkg`。要取回原包时，以这个中间包为源，选回原来的格式，留空目标模板。程序核对原包和中间包的正文、音频等信息后，逐字节写回原文件的内容。已经成功导入并保留原包的游戏或额外音轨 UNB 也可按此方式恢复。

### 命令行示例

```sh
swift run penconvert formats
swift run penconvert inspect-package "源书.nob"
swift run penconvert convert-as "旧版.bnf" penpkg "中间书.penpkg" --source-format bnf-v10
swift run penconvert convert-as "中间书.penpkg" bnf "新版.bnf" \
  --template "v11原生模板.bnf" --oid-map "目标笔实测码表.json"
swift run penconvert convert-as "源书.nob" penpkg "中间书.penpkg"
swift run penconvert convert-as "中间书.penpkg" t6nod "目标书.nod" \
  --template "T6原生模板.nod" --book-id 201 --oid-map "实测码表.json" --allow-lossy
swift run penconvert convert-as "小猴原包.bnl" bxl "小猴目标.bxl"
swift run penconvert convert-as "小猴原包.bxl" penpkg "小猴正文.penpkg"
swift run penconvert convert-as "中间书.penpkg" bxl "小猴新包.bxl" --template "Ver03原包.bxl"
swift run penconvert convert-as "小达人原包.dab" penpkg "小达人正文.penpkg"
swift run penconvert convert-as "中间书.penpkg" dab "智能教材.dab" \
  --oid-map "小达人实测码表.json" --cover 51001
swift run penconvert convert-as "双音轨.penpkg" dab-v3 "双音轨教材.dab" --cover 51001
swift run penconvert convert-as "中间书.penpkg" das "目标书.das" \
  --template "目标笔已安装模板.das" --oid-map "目标笔实测码表.json"
swift run penconvert convert-as "中间书.penpkg" dar "目标书.dar" \
  --template "目标笔已安装模板.dar" --oid-map "目标笔实测码表.json" --allow-lossy
swift run penconvert convert-as "中间书.penpkg" unb "新教材.unb" \
  --template "普通v2模板.unb" --oid-map "目标笔实测码表.json" --allow-lossy
```

自制点读书可以通过 `penconvert make-package 清单.json 自制书.penpkg` 从已有 MP3 制作中间包。下例中的 MP3 路径相对于清单文件所在目录。

```json
{
  "title": "我的第一本点读书",
  "coverOIDs": [40000001],
  "points": [
    {"oid": 40000001, "files": ["封面.mp3"]},
    {"oid": 40000002, "files": ["第一句.mp3", "第二句.mp3"], "playback": "ordered"}
  ]
}
```

格式参考包括 [PIYO-PEN-General](https://github.com/Shermanxwz/PIYO-PEN-General)、[OpenPen GMV](https://github.com/604640310fsx-pixel/babybus-g4-pen-reverse)、[xkd-nod-tools](https://github.com/mawag/xkd-nod-tools)、[reading-pen-maker](https://github.com/jadechoulu/reading-pen-maker)、[talking-pen-toolkit](https://github.com/kings0527/talking-pen-toolkit) 和 [xiaodaren-mac](https://github.com/54philos/xiaodaren-mac)。

## 批量转换

**拖入整个文件夹**即可转换其中的 BNF 和 BNL，包括子文件夹。也可在 macOS 首页点击「打开文件或文件夹…」，或在 Windows 点击「选择文件夹…」。选定文件夹后立即开始，结果和报告直接存到各源文件旁。遇到注册码冲突或 NOB 文件名冲突时，结果会写入源文件旁以「-转换」结尾的子文件夹。格式不支持或校验失败的包会跳过，其余文件继续转换，跳过原因可在完成后查看。重复拖入时，App 会核对已有结果及其报告。

单独拖入 BNF 或 BNL 时，音频版可选保存文件名。识别到听写、游戏或需要保留低位点读码与轮换播放的 BNL 时，应用会生成 A8S NOB，可选保存文件夹，文件名沿用开书码。一起拖入多个 BNF 或 BNL 时，可为这批书选择同一输出文件夹。

批量转换会检查输出目录中已有 BNF、BNL 的注册码段，以免与新包冲突。目标笔其他目录里的包和设备缓存需要另行核对。

BNL 转 BNF 时，如果遇到截断的 MP3，App 会在同一本书的完整录音中查找相同的字节，并按 MP3 帧边界恢复片段。转换报告会记录修复的录音、来源和受影响的点读码。找不到可靠匹配时，App 会提示媒体编号和引用它的点读码。

### BNF 与毛毛虫 BNL 的批量转换会保留什么？

App 从源包读取数值点读码、播放列表和 MP3 音频，按原数值点读码重建目标格式的索引和音频，然后回读新包核对对应关系。

- **保留**有效音频点的原数值点读码及对应音频。当前使用固定的目标模板，输出新包会继承模板的部分身份字段。
- **简化**已识别的系统控制和部分非音频事件。BNF 转 BNL 时，轮换或随机播放会变成固定列表。转换报告会记录相关变化，遇到超出支持范围的命令，转换会报错。
- **按原码写出**。同一纸面位置必须在目标笔上产生可命中新包的编号，才能播出对应音频。在目标笔上使用原书前，请先试点实际纸面。

| 样本 | 方向 | 文件级验证 |
| --- | --- | --- |
| 《GoGo 默认卡－儿歌》 | BNF → BNL | 原有的 1 个有效音频码保持一致 |
| 《Who Did That》 | BNL → BNF | 原有的 99 个有效音频码逐个一致 |

## A8S 听写和游戏

macOS 与 Windows 使用同一套原生 NOB 写入器，转换时无需 Wine、Python 或官方 DLL，也无需选择固件和游戏模板。

- **拼音听写**沿用原书入口，依次播放题目并按原记录留出书写时间。
- **识字和答题游戏**保留原普通点读、已识别的游戏入口、答题码和反馈音。支持点图选题、自动出题、按顺序或累计多次答对、课评和三题池等已经验证的题库布局。
- **双语题库**在同名「-转换」目录下分别生成中文和英文提问版。两版使用同一组纸面码，笔中每次只保留一版。
- **兼容差异**会写入转换报告，包括个别继续提示、重复答题计数、课评的错页或超时提示、系统控制及成绩上报。轮换录音按固定顺序逐条播放。

导入 A8S 时保留数字文件名。先在原书上点选书点，再点原书听写或游戏按钮。开书码与识别出的游戏入口可在转换报告中查看。软件验证使用原包和官方播放器回放，纸面识别和多本同装仍需要实体笔验证。

```sh
./dist/penconvert inspect "书名.bnl"
./dist/penconvert convert-kind "书名.bnl"
./dist/penconvert convert-bnl-to-a8s "书名.bnl" "已存在的输出文件夹"
```

## 从源码构建

macOS 构建需要 Swift 6 工具链、用于打包的 Python 3，以及经过验证的 BNF v11 单组和 BNL 模式 2 音频模板。源码仓库不含模板原文件，可用下列环境变量指定本地路径。BNL 编解码组件已内置兼容表，构建音频转换功能无需原始固件。

```sh
PENCONVERT_TEMPLATE_BNF="/path/to/target.bnf" \
PENCONVERT_TEMPLATE_BNL="/path/to/target.bnl" ./scripts/build.sh
swift test
```

构建脚本会为两种架构编译并合并 App 和命令行工具。构建后，可从 `dist/` 打开 App 或运行命令行工具。直接运行 `./dist/penconvert` 可查看命令列表，其中包括包检查、目录转换、音频提取和 BNL 重封包。

```sh
./dist/penconvert convert-folder "./dist/点读包转换.app/Contents/Resources" "/path/to/books"
```

在 Windows 上构建时，使用与目标架构一致的 Swift 工具链、Visual Studio C++ 工具和 .NET 10 SDK。打包脚本默认输出到 `dist/windows/`。

```powershell
./scripts/build-windows.ps1 -TemplateBnf 'C:\templates\target.bnf' -TemplateBnl 'C:\templates\target.bnl'
```

| 路径 | 用途 |
| --- | --- |
| [Sources/PenMac](Sources/PenMac) | SwiftUI 界面、Finder 拖放与保存流程 |
| [Windows](Windows) | Windows Forms 界面、文件资源管理器拖放与保存流程 |
| [Sources/PenCore](Sources/PenCore) | 格式解析、转换、回读校验和码段冲突检查 |
| [Sources/PenCLI](Sources/PenCLI) | 命令行入口 |
| [scripts/a8s](scripts/a8s) | 官方制包库对照工具 |
| [Tests/PenCoreTests](Tests/PenCoreTests) | 解析、写出和冲突检查测试 |
