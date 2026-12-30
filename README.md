<p align="center">
  <img src="assets/AppIcon.png" width="112" alt="点读包转换应用图标">
</p>

# 点读包转换

把已有的点读包转成另一支笔能读取的格式，也可以把多本书合成一个宝宝巴士 G3 点读包。支持 macOS 和 Windows，识别、转换和音频校验都在本机完成。

[下载正式版](#下载与安装) · [第一次转换](#第一次转换) · [格式对照表](docs/formats.md) · [命令行与构建](docs/cli.md) · [反馈问题](https://github.com/Thregren/reading-pen-converter/issues)

## 下载与安装

| 你的电脑 | 下载最新版 | 解压后打开 |
| --- | --- | --- |
| macOS 14 或更高版本，Apple 芯片或 Intel | [macOS 通用版](https://github.com/Thregren/reading-pen-converter/releases/latest/download/ReadingPenConverter-macOS-universal.zip) | `点读包转换.app` |
| Windows，Intel 或 AMD 64 位 | [Windows x64](https://github.com/Thregren/reading-pen-converter/releases/latest/download/ReadingPenConverter-windows-x64.zip) | `ReadingPenConverter.exe` |
| Windows，ARM64 处理器 | [Windows ARM64](https://github.com/Thregren/reading-pen-converter/releases/latest/download/ReadingPenConverter-windows-arm64.zip) | `ReadingPenConverter.exe` |

Windows 请完整解压，保留程序旁的运行库和 `Resources` 文件夹。macOS 版采用本地临时签名，尚未经过 Apple 公证。可用 [SHA-256 校验值](https://github.com/Thregren/reading-pen-converter/releases/latest/download/SHA256SUMS.txt) 核对下载文件。

**[v0.11.0](https://github.com/Thregren/reading-pen-converter/releases/tag/v0.11.0)** 新增学而思与摩比 XES 导入、G3 可选音频压缩，并标明小猴皮皮与小鸡球球共用的 PIYO 格式。

## 第一次转换

以毛毛虫绘本转宝宝巴士 G3 为例，先拿一本书试读。

1. **添加原书。** 解压后，把 `.bnl` 文件拖进窗口。核对识别出的品牌、格式和点位数。拖入文件夹时，可以先从列表移除不想转换的书。
2. **选择目标笔。** 选「宝宝巴士 G3（BNF v11）」。普通点读先保留默认设置，书号留空，无需另找模板。
3. **生成新包。** 选择电脑上的空目录，点击「开始转换」。成功后会看到 `.bnf` 文件、同名的 `.conversion.json` 报告和本批次的日志。
4. **复制到笔里。** 先备份笔内文件。只复制 `.bnf` 到原有可用点读包所在位置，保留文件名末尾的 `_114_书号.bnf`。试一下选书，再点读开头、中间和末尾几页。

> 回读通过表示程序能读回生成的文件。不同品牌可能把同一个纸面位置读成不同的码，选书、播放和联网行为仍需真笔验证。遇到码值差异，请看[实测码表与跨品牌转换](docs/formats.md#跨品牌转换)。

## 按手里的书选格式

| 手里的文件 | 怎么处理 |
| --- | --- |
| 学而思、摩比 `.xes` | 直接拖入，支持兼容 BNF v11 的音频和播放列表。游戏和特殊指令可能无法保留。 |
| 小猴皮皮、小鸡球球 `.bnl` 或 `.bxl` | 部分包共用 PIYO 格式，按包头识别。Ver03 可读普通音频。仅识别出包头时，正文未必能转换。 |
| 小叶子 `.cit` | 支持已验证的双槽布局。转 G3 时，封面转为普通点或跳过静音系统码需确认「允许降级」。 |
| 毛毛虫 `.bnl` | 普通点读可转 G3。转小蝌蚪 A8S 时，需要互动可选「保留游戏与听写」。 |
| 同一本书要给多支笔用 | 先保存为点读中间包 `.penpkg`，再按每支笔的要求分别导出。 |

写出毛毛虫 BNL 和通用 BNF v11 时，正式版带有模板。小达人、小蝌蚪 T6、宝宝巴士 GMV 等格式各有要求，见[全部格式、模板和码值范围](docs/formats.md)。青葫芦导入和宝宝巴士 G4 写出仍待验证。

## 宝宝巴士 G3 的三个常用设置

打开「转换选项」即可调整。G3 使用 `.bnf`，选择「宝宝巴士 GMV」会要求另一种模板。

| 想做什么 | 怎么设置 | 需要注意 |
| --- | --- | --- |
| 逐本转换或合订 | 「合订书名」留空会逐本输出。添加至少两本书并填入书名即可合订。 | 同码点的音频顺序和播放方式须一致。合订包和原分册请分开安装。 |
| 节省空间 | 「音频质量」默认保持原音质。可选 96、64 或 48 kbps，人声可先试 64 kbps。 | 有损压缩请保留原包。程序跳过低码率音频，压缩后未变小也会保留原音频。 |
| 修改书号 | 导入本工具生成的 G3 包，填写未占用的书号，保持原音质，其他选项留空，另存到空目录。 | 仅改文件名不会改变内部书号。自动分配从 742–900 中避开同目录已识别的占用值，还需核对笔内书号。 |

G3 压缩、CIT 中的 PCM WAV 转码以及 Mac 上的 PIYO 混合声道转换需要带 `libmp3lame` 的 FFmpeg。macOS 可用 `brew install ffmpeg` 安装，Windows 请把 `ffmpeg.exe` 所在目录加入 `PATH` 后重启应用。程序不会自动下载编码器。

## 常见问题

**为什么提示「允许降级」？**

目标笔可能无法保留源书的轮换、游戏、封面或其他行为。先看提示，确认接受后再勾选。转换后查看报告中的 `changes` 和 `sourceLimitations`。

**为什么有些书放进了「单独安装」？**

程序发现注册码段冲突，或无法排除与现有包的冲突。请保留两份文件，检查报告中的 `notes`。码段重叠时，新包仍可能有独有录音。[如何核对重码和空位](docs/formats.md#毛毛虫-bnl-注册范围重叠)

**回读通过，笔却找不到书、删包或串读怎么办？**

先单独安装一本，核对文件名、书号、封面码和纸面实测码。[按机型排查](docs/formats.md#回读通过后笔上仍删包或无法选书) 后仍有问题，请[提交 Issue](https://github.com/Thregren/reading-pen-converter/issues/new)，附机型、固件、源格式、目标格式和报错。分享日志前请隐去本地路径、设备编号和个人信息。

## 更多用法

- [格式对照、实机记录与模板要求](docs/formats.md)
- [批量脚本、从 MP3 制书和源码构建](docs/cli.md)
- [版本记录与历史下载](https://github.com/Thregren/reading-pen-converter/releases)

## 参考项目

感谢公开点读包格式研究的作者。相关项目包括 [PIYO-PEN-General](https://github.com/Shermanxwz/PIYO-PEN-General)、[babybus-g4-pen-reverse](https://github.com/604640310fsx-pixel/babybus-g4-pen-reverse)、[xkd-nod-tools](https://github.com/mawag/xkd-nod-tools)、[reading-pen-maker](https://github.com/jadechoulu/reading-pen-maker)、[talking-pen-toolkit](https://github.com/kings0527/talking-pen-toolkit) 和 [xiaodaren-mac](https://github.com/54philos/xiaodaren-mac)。MP3 校验使用 [minimp3](Sources/CMP3Decoder/UPSTREAM.md)。
