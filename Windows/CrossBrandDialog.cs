using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Threading.Tasks;
using System.Windows.Forms;
using System.Drawing;

namespace ReadingPenConverter;

internal sealed class CrossBrandDialog : Form
{
    private sealed record Format(string ID, string Extension, string Label)
    {
        public bool HasBookID => ID is "penpkg" or "nod" or "t6nod" or "gmv";
        public bool HasCover => ID is "penpkg" or "nob" or "nod" or "dab" or "dab-v3" or "das";
        public bool BundledTemplate => ID is "bnl" or "bnf";
        public bool Piyo => ID is "bxl" or "piyo-bnl";
        public bool RestoresSource => ID is "dar" or "das" or "unb";
        public bool HasTemplate => BundledTemplate || Piyo || RestoresSource || ID is "bnf-v10" or "t6nod" or "gmv";
        public override string ToString() => Label;
    }

    private static readonly Format[] Formats = [
        new("penpkg", "penpkg", "点读中间包 (.penpkg)"),
        new("bnl", "bnl", "毛毛虫 BNL"),
        new("bnf", "bnf", "BNF v11"),
        new("bnf-v10", "bnf", "BNF v10"),
        new("nob", "nob", "A8S 普通点读 NOB"),
        new("nod", "nod", "开放 NOD"),
        new("t6nod", "nod", "小蝌蚪 T6 NOD"),
        new("gmv", "gmv", "宝宝巴士 GMV"),
        new("bxl", "bxl", "小猴 BXL"),
        new("piyo-bnl", "bnl", "小猴 BNL"),
        new("dab", "dab", "小达人 DAB v2"),
        new("dab-v3", "dab", "小达人 DAB v3（双音轨）"),
        new("dar", "dar", "小达人 DAR"),
        new("das", "das", "小达人 DAS"),
        new("unb", "unb", "小达人 UNB"),
    ];

    internal static bool SupportsFile(string path)
    {
        var extension = Path.GetExtension(path).TrimStart('.');
        return Formats.Any(format => format.Extension.Equals(extension, StringComparison.OrdinalIgnoreCase));
    }

    private sealed record Row(Label Label, Control Field, Control? Actions)
    {
        public void Show(bool visible)
        {
            Label.Visible = Field.Visible = visible;
            if (Actions != null) Actions.Visible = visible;
        }
    }

    private readonly Func<IEnumerable<string>, Task<string>> runConverter;
    private readonly TextBox source = PathField("请选择点读包");
    private readonly TextBox template = PathField();
    private readonly TextBox sourceTemplate = PathField("自动读取源包");
    private readonly TextBox oidMap = PathField("使用源点读码");
    private readonly TextBox cover = new() { Dock = DockStyle.Fill, PlaceholderText = "沿用源包" };
    private readonly TextBox bookID = new() { Dock = DockStyle.Fill, PlaceholderText = "沿用源包" };
    private readonly ComboBox sourceFormat = FormatPicker();
    private readonly ComboBox target = FormatPicker();
    private readonly CheckBox allowLossy = new() { Text = "允许降级并在报告中列出", AutoSize = true };
    private readonly Label status = new() { Dock = DockStyle.Fill, AutoEllipsis = true, TextAlign = ContentAlignment.MiddleLeft, AccessibleName = "转换状态" };
    private readonly Button options = new() { Text = "展开转换选项", AutoSize = true, Anchor = AnchorStyles.Left };
    private readonly Button convert = new() { Text = "转换并保存…", AutoSize = true };
    private readonly Button close = new() { Text = "关闭", AutoSize = true, DialogResult = DialogResult.Cancel };
    private readonly Button showFolder = new() { Text = "打开输出文件夹", AutoSize = true, Visible = false };
    private readonly TableLayoutPanel fields = new()
    {
        Dock = DockStyle.Top, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, ColumnCount = 3,
    };
    private readonly Row templateRow, sourceTemplateRow, mapRow, coverRow, bookRow, lossRow;
    private bool expanded, busy;
    private int previousContentHeight;
    private string? outputFolder;

    private Format Target => (Format)target.SelectedItem!;
    private Format SourceChoice => (Format)sourceFormat.SelectedItem!;
    private bool HasSourceTemplate => SourceChoice.ID == "gmv" ||
        (SourceChoice.ID.Length == 0 && Path.GetExtension(source.Text).Equals(".gmv", StringComparison.OrdinalIgnoreCase));

    public CrossBrandDialog(Func<IEnumerable<string>, Task<string>> runConverter, string? sourcePath = null)
    {
        this.runConverter = runConverter;
        Text = "跨品牌转换";
        ShowInTaskbar = false;
        MinimizeBox = false;
        AutoScaleDimensions = new SizeF(96, 96);
        AutoScaleMode = AutoScaleMode.Dpi;
        StartPosition = FormStartPosition.CenterParent;
        ClientSize = new Size(600, 275);
        MinimumSize = new Size(470, 260);
        Padding = new Padding(14);

        sourceFormat.Items.Add(new Format("", "", "自动识别"));
        sourceFormat.Items.AddRange(Formats);
        target.Items.AddRange(Formats);
        sourceFormat.SelectedIndex = target.SelectedIndex = 0;

        fields.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        fields.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        fields.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        AddRow("源格式", sourceFormat);
        AddFileRow("源点读包", source, () => SourceChoice.ID.Length > 0
            ? PackageFilter(SourceChoice.Extension)
            : "点读包|" + string.Join(";", Formats.Select(f => "*." + f.Extension).Distinct()), canClear: false);
        AddRow("目标格式", target);
        templateRow = AddFileRow("目标模板", template, () => Target.Piyo
            ? "小猴模板 (*.bnl;*.bxl)|*.bnl;*.bxl" : PackageFilter(Target.Extension));
        // Keep the toggle before its contents in the keyboard navigation order.
        AddRow("", options);
        sourceTemplateRow = AddFileRow("源 GMV 模板", sourceTemplate, () => PackageFilter("gmv"));
        mapRow = AddFileRow("点读码映射", oidMap, () => "JSON (*.json)|*.json");
        coverRow = AddRow("封面点读码", cover);
        bookRow = AddRow("本地书号", bookID);
        lossRow = AddRow("", allowLossy);

        var scroll = new Panel { Dock = DockStyle.Fill, AutoScroll = true, Margin = Padding.Empty };
        scroll.Controls.Add(fields);
        var buttons = new FlowLayoutPanel
        {
            AutoSize = true, Dock = DockStyle.Fill, FlowDirection = FlowDirection.RightToLeft,
            WrapContents = false, Margin = Padding.Empty,
        };
        buttons.Controls.AddRange([close, convert, showFolder]);
        var layout = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 3 };
        layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        layout.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.Controls.Add(scroll, 0, 0);
        status.AutoSize = true;
        layout.Controls.Add(status, 0, 1);
        layout.Controls.Add(buttons, 0, 2);
        Controls.Add(layout);
        AcceptButton = convert;
        CancelButton = close;
        options.Click += (_, _) => { expanded = !expanded; RefreshFields(fitHeight: true); };
        target.SelectedIndexChanged += (_, _) => { template.Clear(); allowLossy.Checked = false; FormatChanged(); };
        sourceFormat.SelectedIndexChanged += (_, _) => { sourceTemplate.Clear(); FormatChanged(); };
        source.TextChanged += (_, _) => { sourceTemplate.Clear(); FormatChanged(); };
        template.TextChanged += (_, _) => { ClearResult(); RefreshFields(); };
        foreach (var input in new[] { sourceTemplate, oidMap, cover, bookID })
            input.TextChanged += (_, _) => OptionChanged();
        allowLossy.CheckedChanged += (_, _) => OptionChanged();
        convert.Click += async (_, _) => await SaveAsync();
        showFolder.Click += (_, _) => Program.OpenFolder(this, outputFolder);
        FormClosing += (_, args) => { if (busy) args.Cancel = true; };
        source.Text = sourcePath ?? "";
        RefreshFields();
        Shown += (_, _) => FitHeight();
        DpiChanged += (_, _) => previousContentHeight = 0;
    }

    private static TextBox PathField(string placeholder = "") =>
        new() { ReadOnly = true, Dock = DockStyle.Fill, PlaceholderText = placeholder };
    private static ComboBox FormatPicker() =>
        new() { DropDownStyle = ComboBoxStyle.DropDownList, Dock = DockStyle.Fill };
    private static string PackageFilter(string extension) => $"点读包 (*.{extension})|*.{extension}";

    private Row AddRow(string title, Control field, Control? actions = null)
    {
        int index = fields.RowCount++;
        fields.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        var label = new Label { Text = title, AutoSize = true, Anchor = AnchorStyles.Left };
        if (title.Length > 0) field.AccessibleName = title;
        fields.Controls.Add(label, 0, index);
        fields.Controls.Add(field, 1, index);
        if (actions != null) fields.Controls.Add(actions, 2, index);
        else fields.SetColumnSpan(field, 2);
        return new Row(label, field, actions);
    }

    private Row AddFileRow(string title, TextBox field, Func<string> filter, bool canClear = true)
    {
        var buttons = new FlowLayoutPanel { AutoSize = true, WrapContents = false, Margin = Padding.Empty };
        var select = new Button { Text = "选择…", AccessibleName = "选择" + title, AutoSize = true };
        select.Click += (_, _) =>
        {
            using var open = new OpenFileDialog { Title = "选择" + field.AccessibleName, Filter = filter() };
            if (open.ShowDialog(this) == DialogResult.OK) field.Text = open.FileName;
        };
        buttons.Controls.Add(select);
        if (canClear)
        {
            var clear = new Button { Text = "清除", AccessibleName = "清除" + title, AutoSize = true, Visible = false };
            clear.Click += (_, _) => field.Clear();
            field.TextChanged += (_, _) => clear.Visible = field.TextLength > 0;
            buttons.Controls.Add(clear);
        }
        return AddRow(title, field, buttons);
    }

    private string? BundledTemplatePath => Target.BundledTemplate
        ? Path.Combine(AppContext.BaseDirectory, "Resources", $"target.{Target.Extension}") : null;

    private bool CanUseSourceTemplate()
    {
        // An intermediate package can retain an embedded native package.
        bool Matches(Format format) => format.ID == "penpkg" ||
            (Target.Piyo && format.Piyo) || (Target.RestoresSource && Target.ID == format.ID);
        if (SourceChoice.ID.Length > 0) return Matches(SourceChoice);
        if (source.TextLength == 0) return true;
        var extension = Path.GetExtension(source.Text).TrimStart('.');
        return Formats.Any(format => format.Extension.Equals(extension, StringComparison.OrdinalIgnoreCase) && Matches(format));
    }

    private void RefreshFields(bool fitHeight = false)
    {
        fields.SuspendLayout();
        templateRow.Show(Target.HasTemplate);
        templateRow.Label.Text = Target.ID switch
        {
            "unb" => "普通 UNB v2 模板",
            "dar" or "das" => "目标笔已安装模板",
            _ => "目标模板",
        };
        template.AccessibleName = templateRow.Label.Text;
        bool bundled = File.Exists(BundledTemplatePath);
        bool required = Target.HasTemplate && !bundled && !((Target.Piyo || Target.RestoresSource) && CanUseSourceTemplate());
        template.PlaceholderText = bundled ? "使用内置模板" : required ? "请选择模板" : "新制包需选择模板";
        sourceTemplateRow.Show(expanded && HasSourceTemplate);
        mapRow.Show(expanded);
        coverRow.Show(expanded && Target.HasCover);
        bookRow.Show(expanded && Target.HasBookID);
        lossRow.Show(expanded && Target.ID != "penpkg");
        UpdateOptionsCaption();
        fields.ResumeLayout(true);
        convert.Enabled = !busy && source.TextLength > 0 && (!required || template.TextLength > 0);
        if (fitHeight) FitHeight();
    }

    private void UpdateOptionsCaption()
    {
        bool hasOptions = oidMap.TextLength > 0 || (HasSourceTemplate && sourceTemplate.TextLength > 0) ||
            (Target.HasCover && cover.TextLength > 0) || (Target.HasBookID && bookID.TextLength > 0) ||
            (Target.ID != "penpkg" && allowLossy.Checked);
        options.Text = expanded ? "收起转换选项" : hasOptions ? "展开转换选项（已设置）" : "展开转换选项";
    }

    private void FitHeight()
    {
        if (!Visible || WindowState != FormWindowState.Normal) return;
        var buttons = convert.Parent!;
        int wanted = fields.PreferredSize.Height + status.PreferredHeight + buttons.PreferredSize.Height +
            Padding.Vertical + status.Margin.Vertical + LogicalToDeviceUnits(8);
        if (wanted == previousContentHeight) return;
        // Add only the changed row height so a manually resized window keeps its extra space.
        int height = previousContentHeight == 0 ? wanted : ClientSize.Height + wanted - previousContentHeight;
        previousContentHeight = wanted;
        var screen = Screen.FromControl(this).WorkingArea;
        int available = screen.Height - (Height - ClientSize.Height);
        ClientSize = new Size(ClientSize.Width, Math.Clamp(height, 1, Math.Max(1, available)));
        if (Bottom > screen.Bottom) Top = Math.Max(screen.Top, screen.Bottom - Height);
    }

    private void ClearResult()
    {
        outputFolder = null;
        showFolder.Visible = false;
        status.Text = "";
    }

    private void FormatChanged()
    {
        ClearResult();
        RefreshFields(fitHeight: true);
    }

    private void OptionChanged()
    {
        ClearResult();
        UpdateOptionsCaption();
    }

    private async Task SaveAsync()
    {
        if (busy || !convert.Enabled) return;
        var format = Target;
        ClearResult();
        string sourcePath = source.Text;
        if (!File.Exists(sourcePath))
        {
            status.Text = "找不到源点读包，请重新选择。";
            return;
        }
        var chosenTemplate = format.HasTemplate && template.TextLength > 0 ? template.Text : BundledTemplatePath;
        List<string> args = [];
        void Add(string flag, string? value)
        {
            if (string.IsNullOrEmpty(value)) return;
            args.Add(flag);
            args.Add(value);
        }
        Add("--source-format", SourceChoice.ID);
        if (HasSourceTemplate) Add("--source-template", sourceTemplate.Text);
        Add("--oid-map", oidMap.Text);
        var inspectOptions = args.ToArray();
        string coverValue = format.HasCover ? cover.Text.Trim() : "";
        string bookValue = format.HasBookID ? bookID.Text.Trim() : "";
        bool permitLoss = format.ID != "penpkg" && allowLossy.Checked;
        bool focusCover = false;
        busy = true;
        fields.Enabled = false;
        convert.Enabled = close.Enabled = false;
        try
        {
            uint? chosenCover = ParseNumber(coverValue, "封面点读码");
            _ = ParseNumber(bookValue, "本地书号");
            var name = Path.GetFileNameWithoutExtension(sourcePath) + "-转换";
            if (format.ID == "nob")
            {
                uint? oid = chosenCover ?? await ReadCoverAsync(sourcePath, inspectOptions);
                if (oid is null)
                {
                    expanded = focusCover = true;
                    RefreshFields(fitHeight: true);
                    throw new InvalidOperationException("请在转换选项中填写 A8S 的封面点读码。");
                }
                name = oid.Value.ToString(CultureInfo.InvariantCulture);
            }
            using var save = new SaveFileDialog
            {
                Title = "保存跨品牌转换结果",
                Filter = $"点读包 (*.{format.Extension})|*.{format.Extension}",
                DefaultExt = format.Extension,
                FileName = $"{name}.{format.Extension}",
                OverwritePrompt = false,
            };
            status.Text = "";
            if (save.ShowDialog(this) != DialogResult.OK) return;
            Add("--template", chosenTemplate);
            Add("--cover", coverValue);
            Add("--book-id", bookValue);
            if (permitLoss) args.Add("--allow-lossy");
            status.Text = "正在转换并回读校验…";
            await runConverter(new[] { "convert-as", sourcePath, format.ID, save.FileName }.Concat(args));
            if (!File.Exists(save.FileName) || !File.Exists(save.FileName + ".conversion.json"))
                throw new IOException("转换程序未生成完整的输出文件。");
            outputFolder = Path.GetDirectoryName(save.FileName);
            showFolder.Visible = outputFolder is not null;
            status.Text = $"已保存 {Path.GetFileName(save.FileName)} 和转换报告。";
        }
        catch (Exception error)
        {
            status.Text = "转换未完成。";
            MessageBox.Show(this, error.Message, Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
        finally
        {
            busy = false;
            fields.Enabled = close.Enabled = true;
            RefreshFields();
            if (focusCover) cover.Focus();
        }
    }

    private static uint? ParseNumber(string value, string name)
    {
        if (value.Length == 0) return null;
        if (!uint.TryParse(value, NumberStyles.None, CultureInfo.InvariantCulture, out uint result))
            throw new ArgumentException($"{name}必须是十进制无符号整数。");
        return result;
    }

    private async Task<uint?> ReadCoverAsync(string sourcePath, string[] inspectOptions)
    {
        status.Text = "正在读取开书点读码…";
        var contents = await runConverter(new[] { "inspect-package", sourcePath }.Concat(inspectOptions));
        using var summary = JsonDocument.Parse(contents);
        var covers = summary.RootElement.GetProperty("covers");
        return covers.GetArrayLength() == 0 ? null : covers[0].GetUInt32();
    }
}
