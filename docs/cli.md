[返回首页](../README.md) · [格式对照表](formats.md)

# 命令行

从源码目录使用 `swift run penconvert`。也可以运行本地构建产生的 `dist/penconvert`，或 Windows 版目录中的 `penconvert.exe`。

```sh
# 查看支持的目标与源包信息
swift run penconvert formats
swift run penconvert identify "绘本目录" "另一本.bnf"
swift run penconvert inspect-package "源书.nob"

# 按所选目标批量导出到已有目录
swift run penconvert convert-selected penpkg "输出目录" -- "第一本.bnf" "第二本.bnl"
swift run penconvert convert-selected bnl "输出目录" --template "毛毛虫模板.bnl" -- "中间书.penpkg"
swift run penconvert convert-selected babybus-g3 "输出目录" -- "毛毛虫的点读包"
swift run penconvert convert-selected babybus-g3 "输出目录" --mp3-kbps 64 --merge-title "第一辑" -- 上.xes 下.xes
swift run penconvert convert-selected a8s-game "输出目录" -- "游戏书.penpkg"

# 指定单个输出文件
swift run penconvert convert-as "小猴原书.bnl" penpkg "中间书.penpkg" --source-format piyo-bnl
swift run penconvert convert-as "中间书.penpkg" bxl "目标书.bxl" --template "小猴模板.bxl"
swift run penconvert convert-as "中间书.penpkg" t6nod "目标书.nod" \
  --template "T6模板.nod" --book-id 201 --oid-map "实测码表.json"
swift run penconvert convert-as "中间书.penpkg" dab "智能教材.dab" \
  --oid-map "实测码表.json" --cover 51001
swift run penconvert convert-as "中间书.penpkg" das "目标书.das" \
  --template "已安装模板.das" --oid-map "实测码表.json"
```

命令行需要模板时请用 `--template` 指定。允许简化播放行为用 `--allow-lossy`，Mac 上为小猴统一混合声道需再加 `--normalize-channels`。不同格式的源模板、目标模板和实测码表请分别提供。

- `identify` 只读识别并返回 JSON 数组。`convert-selected` 每行输出一条 JSON 事件，最后的 `summary` 包含成功数、失败数、输出路径和日志路径。批量调用请检查 `failed`。出现 `isolated: true` 表示有包需要分开安装。
- 批量路径很长时，可把 UTF-8 JSON 路径数组写入标准输入。先用 `identify --paths-stdin` 展开目录，再向 `convert-selected 目标 目录 --paths-stdin` 传入已确认的文件列表。
- `convert-as` 使用指定的文件名。发生注册码冲突会停止写入，便于脚本自行安排目录。

## 从 MP3 制作点读书

把以下内容保存为 `清单.json`，音频路径相对于清单所在目录。运行 `swift run penconvert make-package 清单.json 自制书.penpkg`，再将中间包拖进主窗口选择目标格式。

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

## 多本合订为一个 G3 包

添加至少两本普通点读书，目标选宝宝巴士 G3。在「转换选项」中填写「合订书名」和一个未占用的本地书号。合订书名留空仍逐本输出。命令行示例如下。

    penconvert convert-selected babybus-g3 输出目录 --merge-title 第一辑 --book-id 742 -- 第一册.bnl 第二册.bnl

合订保留纸面点读码，复用相同音频。重复码只有在音频序列和播放方式完全一致时才合并，否则整批停止并报告文件名和冲突码。合订跨度中的空位也可能占用注册码段，请勿同时安装分册。转换需要在内存中处理所有分册。单个包仍受 G3 写入器码段和音轨数量限制。

## 从源码构建

**macOS** 需要 Swift 6、Python 3 和经过验证的 BNF v11 单组模板与毛毛虫 BNL 模式 2 模板。源码仓库不包含原厂模板。打包脚本会生成 Apple 芯片和 Intel 通用版应用、ZIP 和命令行工具。

```sh
swift test
PENCONVERT_TEMPLATE_BNF="/path/to/target.bnf" \
PENCONVERT_TEMPLATE_BNL="/path/to/target.bnl" ./scripts/build.sh
```

**Windows** 需要匹配目标架构的 Swift 工具链、Visual Studio C++ 构建工具和 .NET 10 SDK。输出在 `dist/windows/`。

```powershell
./scripts/build-windows.ps1 -Architecture x64 -TemplateBnf 'C:\templates\target.bnf' -TemplateBnl 'C:\templates\target.bnl'
```

解析器、中间模型、目标写入器和转换会话在 [PenCore](../Sources/PenCore)。[Mac 界面](../Sources/PenMac) 直接使用同一核心，[Windows 界面](../Windows) 通过 [命令行工具](../Sources/PenCLI) 读取识别结果和实时事件。[回归测试](../Tests/PenCoreTests) 覆盖各格式读写、码表、冲突、音频与日志。
