# 点读包转换

在 macOS 和 Windows 上离线转换点读包。原有批量入口支持 **🐛 BNL**、**小时候的🐸 BNF** 和 **A8S NOB** 游戏制包，「跨品牌转换」入口使用统一点读中间包连接其他品牌。

| 用途 | macOS | Windows |
| --- | --- | --- |
| BNF v11 ↔ BNL 模式 2 音频转换 | 支持文件夹批量转换 | 支持文件夹批量转换 |
| BNL 识字、拼音听写与游戏 → A8S NOB | 内置制包 | 内置制包 |
| 跨品牌普通音频点读 | 跨品牌转换面板 | 跨品牌转换面板 |

## macOS 快速开始

需要 **macOS 14 或更新版本**。App 是通用二进制，适用于 Apple 芯片（arm64）和 64 位 Intel（x86_64）Mac。从 [GitHub Releases](https://github.com/Thregren/reading-pen-converter/releases/latest) 下载 `ReadingPenConverter-macOS-universal.zip`，解压后打开「点读包转换」。当前构建使用本地临时签名，尚未经过 Apple 公证。

- **拖入文件夹**。App 自动扫描并转换其中的点读包，每个结果保存到原文件旁。
- **拖入单个或多个点读包**。也可以点击“选择点读包”，然后选一个输出位置。

App 自动识别格式和转换方向，使用内置模板转换音频包。识别到听写、游戏或需要保留低位点读码与轮换播放的 BNL 时，会生成 A8S NOB。转换结果旁会生成一份 `.conversion.json` 报告。

## Windows 快速开始

选择 x64（Intel、AMD）或 ARM64 便携版 ZIP，完整解压后双击 `ReadingPenConverter.exe`。从文件资源管理器拖入整个文件夹即可原地转换。拖入单个或多个 `.bnf`、`.bnl` 文件时，可以选择输出位置。ZIP 内含运行库和目标模板。 [下载 Windows 版](https://github.com/Thregren/reading-pen-converter/releases/latest)

转换在本机完成，原始文件保持原样。App 会检查同目录的 BNF 和 BNL 注册范围。笔内已有包、其他目录和设备缓存需要另行核对。

## 批量转换

**拖入整个文件夹**即可转换其中的 BNF 和 BNL，包括子文件夹。转换立即开始，结果和报告直接存到各源文件旁。遇到注册码冲突或 NOB 文件名冲突时，结果会写入源文件旁以「-转换」结尾的子文件夹。格式不支持或校验失败的包会跳过，其余文件继续转换，跳过原因可在完成后查看。重复拖入时，App 会核对已有结果及其报告。

只拖入单个点读包时，音频版可选保存文件名，NOB 可选保存文件夹。拖入多个点读包可统一选择输出文件夹。NOB 使用开书码作为文件名。

BNL 转 BNF 时，如果遇到截断的 MP3，App 会在同一本书的完整录音中查找相同的字节，并按 MP3 帧边界恢复片段。转换报告会记录修复的录音、来源和受影响的点读码。找不到可靠匹配时，App 会提示媒体编号和引用它的点读码。

## 转换会保留什么？

App 从源包读取数值点读码、播放列表和 MP3 音频，按原数值点读码重建目标格式的索引和音频，然后回读新包核对对应关系。

- **保留**有效音频点的原数值点读码及对应音频。当前使用固定的目标模板，输出新包会继承模板的部分身份字段。
- **简化**已识别的系统控制和部分非音频事件。BNF 转 BNL 时，轮换或随机播放会变成固定列表。转换报告会记录相关变化，遇到超出支持范围的命令，转换会报错。
- **按原码写出**。同一纸面位置必须在目标笔上产生可命中新包的编号，才能播出对应音频。在目标笔上使用原书前，请先试点实际纸面。

| 样本 | 方向 | 文件级验证 |
| --- | --- | --- |
| 《GoGo 默认卡－儿歌》 | BNF → BNL | 原有的 1 个有效音频码保持一致 |
| 《Who Did That》 | BNL → BNF | 原有的 99 个有效音频码逐个一致 |

## 跨品牌转换

从主窗口点「跨品牌转换…」，分别选择「源格式」和「目标格式」，再选择文件。源格式默认自动识别，也可明确指定，例如区分两种 BNL 或两个 BNF 版本。程序使用统一点读中间包在内存中完成一次转换。目标选 `.penpkg` 可以保存中间结果，稍后用另一套码表或目标格式重新导出。中间包记录数值点读码、封面码、MP3、播放顺序、书号和源格式限制。

| 格式 | 可导入的内容 | 写出条件 |
| --- | --- | --- |
| 毛毛虫 BNL | v103 模式 2 的普通音频点及播放列表 | 兼容的 BNL 模板 |
| BNF v10 | 已验证低位码布局的普通音频点及播放列表 | 原生 v10 低位码模板，1–99997 正文码，顺序播放 |
| BNF v11 | 普通音频点，含顺序、轮换和已识别的随机模式 | 已验证的 v11 单组模板，点读码至少为 100000 |
| 小蝌蚪 A8S NOB | V3 普通音频点及封面，含常见顺序和轮换 | 已知的开书点读码，安装时保留同码的数字文件名 |
| 小蝌蚪 T6 NOD | V1 普通内容点，每码最多四段主音轨 | 同机型原生普通点读 NOD 模板，可用书号 |
| 开放 NOD | 实验性 V1 开书模式，每码一段音频 | 已知封面点读码和本地书号 |
| 宝宝巴士 GMV | 可校验音频的模式 0 和 1 普通点读 | 同机型原生 GMV 模板、可用书号；读入时也可指定源模板 |
| 小猴皮皮 BNL / BXL | 已验证的 Ver03 连续正文码、单段 MP3，另保留完整原包 | 原包可切换 BNL / BXL 模式。重建正文使用已验证的 Ver03 模板、连续码及每码一段 MP3 |
| 小达人 DAB v2 / v3 | 正文索引、MP3、已确认的封面码及 v3 双音轨轮换 | 需要已知的封面码及 1–56000 的正文码。v2 每码单段，v3 每码两槽轮换 |
| 小达人 DAR / DAS / UNB | 已识别版本的正文和原包 | 从原样中间包恢复同格式原始字节 |

转换默认拦截已识别的行为损失。确认可以接受时，勾选「允许降级」或使用 `--allow-lossy`。封面改为普通点、轮换改为顺序及超出音频槽后的无重编码拼接都会写入 `.conversion.json`。要在 A8S 保留已支持的 BNL 游戏和听写，请使用原有游戏制包入口。

异品牌笔可能把同一纸面读成不同的编号。已经实测两个编号时，可导入 `{"原码": 目标码}` 格式的 JSON，例如 `{"40000001": 53000001}`。码表里的数值要用十进制。文件回读覆盖点位与音频，纸面识别和设备登记需要实体笔确认。

小猴原包导入时，已解出的正文可导往其他品牌。中间包仍保留原生正文，音频和码位未改时可以无损写回 BNL/BXL。修改过的中间包会走模板制包并回读核对码和音频。没有独立封面字段的小猴布局会把指定封面码保留为普通音频点，需要显式允许降级。

小达人已确认的引导音频、无码封面及部分 UNB 附加音轨也可保存在中间包。跨品牌导出使用已匹配点读码的音轨。智能 DAB v2/v3 是供麦芽客户端安装的制包文件。v3 会在原本只有一段音频的点位上为两槽写入同一段。小猴样本的点读码超过小达人的范围，导出 DAB 时需提供小达人实际读到的码。安装版恢复沿用原包的设备和槽位信息。[小达人安装格式参考](https://github.com/kings0527/talking-pen-toolkit)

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
