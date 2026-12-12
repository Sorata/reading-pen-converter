import SwiftUI
import AppKit
import UniformTypeIdentifiers
import PenCore

private struct ConversionForm: Equatable {
    var source: URL?
    var sourceFormat: ReadingPackage.Format?
    var target = ReadingPackage.Format.penpkg {
        didSet {
            if target != oldValue {
                template = nil
                allowLossy = false
            }
        }
    }
    var template: URL?
    var sourceTemplate: URL?
    var mapping: URL?
    var cover = ""
    var bookID = ""
    var allowLossy = false

    var sourceExtension: String? { sourceFormat?.fileExtension ?? source?.pathExtension.lowercased() }
    var usesSourceTemplate: Bool { sourceExtension == "gmv" }
    var hasCustomOptions: Bool {
        mapping != nil || (usesSourceTemplate && sourceTemplate != nil)
            || (target.storesCoverOIDs && !cover.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            || (target.supportsBookID && !bookID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            || (target != .penpkg && allowLossy)
    }
    var bundledTemplate: URL? {
        guard target == .bnl || target == .bnf else { return nil }
        return Bundle.main.url(forResource: "target", withExtension: target.fileExtension)
    }
    var needsTemplate: Bool {
        switch target.targetTemplatePolicy {
        case .none: return false
        case .required: return bundledTemplate == nil
        case .sourceOrTemplate:
            guard let sourceExtension, sourceExtension != "penpkg" else { return false }
            if target == .bxl || target == .piyoBNL {
                if let sourceFormat { return sourceFormat != .bxl && sourceFormat != .piyoBNL }
                return sourceExtension != "bxl" && sourceExtension != "bnl"
            }
            return sourceExtension != target.fileExtension
        }
    }
}

struct CrossBrandConversionView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var form: ConversionForm
    @State private var expanded = false
    @State private var busy = false
    @State private var error: String?
    @State private var output: URL?
    @State private var report: ReadingPackageConversion.Report?

    init(source: URL? = nil) {
        _form = State(initialValue: ConversionForm(source: source))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("跨品牌转换").font(.title2.bold()).padding(.horizontal, 20).padding(.top, 16)
            Form {
                Section("输入") {
                    Picker("源格式", selection: $form.sourceFormat) {
                        Text("自动识别").tag(nil as ReadingPackage.Format?)
                        ForEach(ReadingPackage.Format.allCases, id: \.self) { format in
                            Text(label(format)).tag(Optional(format))
                        }
                    }
                    fileRow("源点读包", selected: $form.source,
                            formats: form.sourceFormat.map { [$0.fileExtension] } ?? Self.sourceExtensions,
                            placeholder: "请选择文件", canClear: false)
                }
                Section("输出") {
                    Picker("目标格式", selection: $form.target) {
                        ForEach(ReadingPackage.Format.outputFormats, id: \.self) { format in
                            Text(label(format)).tag(format)
                        }
                    }
                    if form.target.targetTemplatePolicy != .none { targetTemplateRow }
                }
                DisclosureGroup(isExpanded: $expanded) {
                    if form.usesSourceTemplate {
                        fileRow("源 GMV 模板", selected: $form.sourceTemplate, formats: ["gmv"])
                    }
                    fileRow("点读码映射", selected: $form.mapping, formats: ["json"])
                    if form.target.storesCoverOIDs {
                        TextField("封面点读码", text: $form.cover, prompt: Text("沿用源包"))
                    }
                    if form.target.supportsBookID {
                        TextField("本地书号", text: $form.bookID, prompt: Text("沿用源包"))
                    }
                    if form.target != .penpkg {
                        Toggle("允许降级并在报告中记录", isOn: $form.allowLossy)
                    }
                } label: {
                    HStack {
                        Text("转换选项")
                        if !expanded && form.hasCustomOptions {
                            Text("已设置").foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(busy)
            if let error {
                statusText(error, isError: true)
            } else if let report {
                statusText((["已保存 \(report.pointCount) 个点位、\(report.trackCount) 段音频。"] + report.changes).joined(separator: "\n"), isError: false)
            }
            Divider()
            HStack {
                if busy {
                    ProgressView().controlSize(.small)
                    Text("正在转换…").foregroundStyle(.secondary)
                } else if let output {
                    Button("在 Finder 中查看") { NSWorkspace.shared.activateFileViewerSelecting([output]) }
                }
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction).disabled(busy)
                Button("转换并保存…") { Task { await convert() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(busy || form.source == nil || (form.needsTemplate && form.template == nil))
            }.padding(16)
        }
        .frame(minWidth: 470, idealWidth: 540, maxWidth: 720, minHeight: 350, idealHeight: 475, maxHeight: 670)
        .interactiveDismissDisabled(busy)
        .onChange(of: form) { old, new in
            if old.source != new.source || old.sourceFormat != new.sourceFormat { form.sourceTemplate = nil }
            clearResult()
        }
    }

    static let sourceExtensions = Set(ReadingPackage.Format.allCases.map(\.fileExtension)).sorted()

    private var targetTemplateRow: some View {
        let piyo = form.target == .bxl || form.target == .piyoBNL
        let title = switch form.target {
        case .dar, .das: "目标笔已安装模板"
        case .unb: "普通 UNB v2 模板"
        default: "目标模板"
        }
        let placeholder = if form.bundledTemplate != nil { "使用内置模板" }
            else if form.needsTemplate { "请选择模板" }
            else { "新制包需选择模板" }
        return fileRow(title, selected: $form.template, formats: piyo ? ["bnl", "bxl"] : [form.target.fileExtension],
                       placeholder: placeholder, canClear: !form.needsTemplate)
            .help(form.target.targetTemplatePolicy == .sourceOrTemplate ? "使用原包中的模板或选择目标笔模板。" : title)
    }

    private func statusText(_ text: String, isError: Bool) -> some View {
        ViewThatFits(in: .vertical) {
            Text(text).fixedSize(horizontal: false, vertical: true)
            ScrollView { Text(text).frame(maxWidth: .infinity, alignment: .leading) }
        }
        .font(.callout).foregroundStyle(isError ? Color.red : Color.secondary)
        .frame(maxWidth: .infinity, maxHeight: 72, alignment: .leading)
        .textSelection(.enabled).padding(.horizontal, 20).padding(.bottom, 8)
    }

    private func label(_ format: ReadingPackage.Format) -> String {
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
            return "小达人 \(format.rawValue.uppercased())"
        }
    }

    private func fileRow(_ title: String, selected: Binding<URL?>, formats: [String],
                         placeholder: String = "可选", canClear: Bool = true) -> some View {
        LabeledContent(title) {
            HStack {
                Text(selected.wrappedValue?.lastPathComponent ?? placeholder)
                    .foregroundStyle(selected.wrappedValue == nil ? Color.secondary : Color.primary)
                    .lineLimit(1).truncationMode(.middle)
                    .help(selected.wrappedValue?.path ?? placeholder)
                Button(selected.wrappedValue == nil ? "选择…" : "更换…") {
                    let panel = NSOpenPanel()
                    panel.title = title
                    panel.allowedContentTypes = formats.compactMap { UTType(filenameExtension: $0) }
                    if panel.runModal() == .OK { selected.wrappedValue = panel.url }
                }
                .accessibilityLabel("选择" + title)
                if canClear && selected.wrappedValue != nil {
                    Button { selected.wrappedValue = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .accessibilityLabel("清除" + title).help("清除" + title)
                }
            }
        }
    }

    private func clearResult() {
        error = nil
        output = nil
        report = nil
    }

    private func convert() async {
        let settings = form
        guard let source = settings.source, !busy else { return }
        busy = true
        defer { busy = false }
        clearResult()

        let format = settings.target
        var options = ReadingPackageConversion.Options()
        options.sourceFormat = settings.sourceFormat
        options.template = settings.template ?? settings.bundledTemplate
        options.sourceTemplate = settings.usesSourceTemplate ? settings.sourceTemplate : nil
        options.allowLossy = settings.allowLossy && format != .penpkg

        func number(_ field: String, name: String) throws -> UInt32? {
            let value = field.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { return nil }
            guard value.utf8.allSatisfy({ (48...57).contains($0) }), let result = UInt32(value) else {
                throw PenError.invalid("\(name)必须是十进制无符号整数。")
            }
            return result
        }
        do {
            if format.storesCoverOIDs { options.coverOID = try number(settings.cover, name: "封面点读码") }
            if format.supportsBookID { options.bookID = try number(settings.bookID, name: "本地书号") }
            if let mapping = settings.mapping {
                options.oidMap = try await Task.detached(priority: .userInitiated) {
                    try ReadingPackageConversion.readOIDMap(mapping)
                }.value
            }
            let conversionOptions = options
            var name = source.deletingPathExtension().lastPathComponent + "-转换"
            if format == .nob {
                if let chosen = conversionOptions.coverOID {
                    name = String(chosen)
                } else {
                    let found = try await Task.detached(priority: .userInitiated) {
                        let original = try ReadingPackageConversion.read(source, sourceTemplate: conversionOptions.sourceTemplate,
                                                                         as: conversionOptions.sourceFormat)
                        return try original.remapping(conversionOptions.oidMap).coverOIDs.first
                    }.value
                    guard let found else { throw PenError.invalid("请在转换选项中填写 A8S 的封面点读码。") }
                    name = String(found)
                }
            }
            let panel = NSSavePanel()
            panel.allowedContentTypes = [UTType(filenameExtension: format.fileExtension) ?? .data]
            panel.nameFieldStringValue = name + "." + format.fileExtension
            guard panel.runModal() == .OK, let destination = panel.url else { return }
            report = try await Task.detached(priority: .userInitiated) {
                try ReadingPackageConversion.convert(source, to: destination, as: format, options: conversionOptions)
            }.value
            output = destination
        } catch {
            self.error = error.localizedDescription
            expanded = true
        }
    }
}
