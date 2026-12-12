import SwiftUI
import AppKit
import UniformTypeIdentifiers
import PenCore

struct CrossBrandConversionView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var source: URL?
    @State private var sourceFormat: ReadingPackage.Format?
    @State private var target = ReadingPackage.Format.penpkg
    @State private var template: URL?
    @State private var sourceTemplate: URL?
    @State private var mapping: URL?
    @State private var cover = ""
    @State private var bookID = ""
    @State private var allowLossy = false
    @State private var busy = false
    @State private var error: String?
    @State private var output: URL?
    @State private var report: ReadingPackageConversion.Report?

    init(source: URL? = nil) {
        _source = State(initialValue: source)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("跨品牌转换").font(.title2.bold())
            Form {
                Picker("源格式", selection: $sourceFormat) {
                    Text("自动识别").tag(nil as ReadingPackage.Format?)
                    ForEach(ReadingPackage.Format.allCases, id: \.self) { format in
                        Text(label(format)).tag(Optional(format))
                    }
                }
                fileRow("源点读包", selected: $source,
                        formats: sourceFormat.map { [$0.fileExtension] } ?? Self.sourceExtensions)
                Picker("目标格式", selection: $target) {
                    ForEach(ReadingPackage.Format.outputFormats, id: \.self) { format in
                        Text(label(format, restoring: true)).tag(format)
                    }
                }
                if target == .bnl || target == .bnf {
                    if Bundle.main.url(forResource: "target", withExtension: target.fileExtension) == nil {
                        fileRow("目标模板", selected: $template, formats: [target.fileExtension])
                    }
                } else if target == .t6nod || target == .gmv || target == .bnf10 {
                    fileRow("目标模板", selected: $template, formats: [target.fileExtension])
                } else if target == .bxl || target == .piyoBNL {
                    fileRow("小猴模板（跨品牌制包需要）", selected: $template, formats: ["bnl", "bxl"])
                }
                if sourceFormat == .gmv || (sourceFormat == nil && source?.pathExtension.lowercased() == "gmv") {
                    fileRow("源 GMV 模板（可选）", selected: $sourceTemplate, formats: ["gmv"])
                }
                if supportsCover(target) {
                    TextField("封面点读码（可选）", text: $cover)
                }
                if target == .penpkg || target == .nod || target == .t6nod || target == .gmv {
                    TextField("本地书号（可沿用源包）", text: $bookID)
                }
                fileRow("点读码映射（可选）", selected: $mapping, formats: ["json"])
                if target != .penpkg {
                    Toggle("允许降级并在报告中列出", isOn: $allowLossy)
                }
            }.formStyle(.grouped).disabled(busy)
            if let report {
                Text("已保存 \(report.pointCount) 个点读点、\(report.trackCount) 段音频。").foregroundStyle(.secondary)
                if !report.changes.isEmpty {
                    Text(report.changes.joined(separator: "\n")).font(.callout).foregroundStyle(.secondary)
                }
            }
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction).disabled(busy)
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                if let output {
                    Button("在 Finder 中查看") { NSWorkspace.shared.activateFileViewerSelecting([output]) }
                }
                Button("转换并保存…", action: convert).keyboardShortcut(.defaultAction).disabled(source == nil || busy)
            }
        }
        .padding(20)
        .frame(width: 535)
        .interactiveDismissDisabled(busy)
        .onChange(of: target) { template = nil; report = nil; output = nil; error = nil }
        .onChange(of: source) { sourceTemplate = nil; report = nil; output = nil; error = nil }
        .onChange(of: sourceFormat) { sourceTemplate = nil; report = nil; output = nil; error = nil }
    }

    private static let sourceExtensions = Set(ReadingPackage.Format.allCases.map(\.fileExtension)).sorted()

    private func label(_ format: ReadingPackage.Format, restoring: Bool = false) -> String {
        switch format {
        case .penpkg: return "点读中间包 (.penpkg)"
        case .bnl: return "毛毛虫 BNL"
        case .bnf: return "BNF v11"
        case .bnf10: return "BNF v10"
        case .nob: return "A8S 普通点读 NOB"
        case .nod: return "开放 NOD"
        case .t6nod: return "小蝌蚪 T6 NOD"
        case .gmv: return "宝宝巴士 GMV"
        case .bxl: return "小猴 BXL"
        case .piyoBNL: return "小猴 BNL"
        case .dab: return "小达人智能 DAB v2"
        case .dab3: return "小达人 DAB v3（双音轨）"
        case .dar, .das, .unb:
            return "小达人 \(format.rawValue.uppercased())" + (restoring ? "（恢复原包）" : "")
        }
    }

    private func supportsCover(_ format: ReadingPackage.Format) -> Bool {
        [.penpkg, .nob, .nod, .dab, .dab3].contains(format)
    }

    private func fileRow(_ title: String, selected: Binding<URL?>, formats: [String]) -> some View {
        LabeledContent(title) {
            HStack {
                Text(selected.wrappedValue?.lastPathComponent ?? "未选择").lineLimit(1).truncationMode(.middle)
                Button("选择…") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = formats.compactMap { UTType(filenameExtension: $0) }
                    if panel.runModal() == .OK { selected.wrappedValue = panel.url }
                }
                if selected.wrappedValue != nil {
                    Button("清除") { selected.wrappedValue = nil }
                }
            }
        }
    }

    private func convert() {
        guard let source else { return }
        let format = target
        var options = ReadingPackageConversion.Options()
        options.sourceFormat = sourceFormat
        options.template = template
        if options.template == nil, format == .bnl || format == .bnf {
            options.template = Bundle.main.url(forResource: "target", withExtension: format.fileExtension)
        }
        options.sourceTemplate = sourceTemplate
        options.coverOID = supportsCover(format) ? UInt32(cover) : nil
        options.bookID = (format == .penpkg || format == .nod || format == .t6nod || format == .gmv) ? UInt32(bookID) : nil
        options.allowLossy = allowLossy && format != .penpkg
        do {
            if !cover.isEmpty && options.coverOID == nil && supportsCover(format) {
                throw PenError.invalid("封面点读码必须是十进制无符号整数。")
            }
            if !bookID.isEmpty && options.bookID == nil && (format == .penpkg || format == .nod || format == .t6nod || format == .gmv) {
                throw PenError.invalid("本地书号必须是十进制无符号整数。")
            }
            if let mapping {
                options.oidMap = try ReadingPackageConversion.readOIDMap(mapping)
            }
        } catch {
            self.error = error.localizedDescription
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: format.fileExtension) ?? .data]
        let suggested = format == .nob ? options.coverOID.map(String.init) : nil
        panel.nameFieldStringValue = (suggested ?? source.deletingPathExtension().lastPathComponent + "-转换") + "." + format.fileExtension
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        let conversionOptions = options
        busy = true
        error = nil
        output = nil
        report = nil
        Task {
            do {
                report = try await Task.detached(priority: .userInitiated) {
                    try ReadingPackageConversion.convert(source, to: destination, as: format, options: conversionOptions)
                }.value
                output = destination
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }
}
