using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Threading.Tasks;
using System.Windows.Forms;
using System.Drawing;

namespace ReadingPenConverter;

internal sealed class CrossBrandDialog : Form
{
    private sealed record Target(string ID, string Extension, string Label)
    {
        public override string ToString() => Label;
    }

    private readonly Func<IEnumerable<string>, Task<string>> runConverter;
    private readonly TextBox source = new() { ReadOnly = true, Dock = DockStyle.Fill };
    private readonly TextBox template = new() { ReadOnly = true, Dock = DockStyle.Fill };
    private readonly TextBox sourceTemplate = new() { ReadOnly = true, Dock = DockStyle.Fill };
    private readonly TextBox oidMap = new() { ReadOnly = true, Dock = DockStyle.Fill };
    private readonly TextBox cover = new() { Dock = DockStyle.Fill };
    private readonly TextBox bookID = new() { Dock = DockStyle.Fill };
    private readonly ComboBox sourceFormat = new() { DropDownStyle = ComboBoxStyle.DropDownList, Dock = DockStyle.Fill };
    private readonly ComboBox target = new() { DropDownStyle = ComboBoxStyle.DropDownList, Dock = DockStyle.Fill };
    private readonly CheckBox allowLossy = new() { Text = "允许降级并在报告中列出", AutoSize = true };
    private readonly Label status = new() { Dock = DockStyle.Fill, AutoEllipsis = true };
    private readonly Button convert = new() { Text = "转换并保存…", AutoSize = true };
    private readonly Button close = new() { Text = "关闭", AutoSize = true, DialogResult = DialogResult.Cancel };
    private readonly Button showFolder = new() { Text = "打开输出文件夹", AutoSize = true, Enabled = false };
    private string? outputFolder;
    private bool busy;

    public CrossBrandDialog(Func<IEnumerable<string>, Task<string>> runConverter)
    {
        this.runConverter = runConverter;
        Text = "跨品牌转换";
        AutoScaleMode = AutoScaleMode.Dpi;
        StartPosition = FormStartPosition.CenterParent;
        ClientSize = new Size(625, 415);
        MinimumSize = new Size(575, 440);
        Target[] formats = [
            new Target("penpkg", "penpkg", "点读中间包 (.penpkg)"),
            new Target("bnl", "bnl", "毛毛虫 BNL"),
            new Target("bnf", "bnf", "BNF v11"),
            new Target("bnf-v10", "bnf", "BNF v10"),
            new Target("nob", "nob", "A8S 普通点读 NOB"),
            new Target("nod", "nod", "开放 NOD"),
            new Target("t6nod", "nod", "小蝌蚪 T6 NOD"),
            new Target("gmv", "gmv", "宝宝巴士 GMV"),
            new Target("bxl", "bxl", "小猴 BXL"),
            new Target("piyo-bnl", "bnl", "小猴 BNL"),
            new Target("dab", "dab", "小达人 DAB v2"),
            new Target("dab-v3", "dab", "小达人 DAB v3（双音轨）"),
            new Target("dar", "dar", "小达人 DAR"),
            new Target("das", "das", "小达人 DAS"),
            new Target("unb", "unb", "小达人 UNB"),
        ];
        sourceFormat.Items.Add(new Target("", "", "自动识别"));
        foreach (var format in formats)
        {
            sourceFormat.Items.Add(format);
            target.Items.Add(format.ID is "dar" or "das" or "unb" ? format with { Label = format.Label + "（恢复原包）" } : format);
        }
        sourceFormat.SelectedIndex = 0;
        target.SelectedIndex = 0;
        var form = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 3, Padding = new Padding(14) };
        form.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        form.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        form.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));

        void Row(string title, Control input, string? filter = null)
        {
            int index = form.RowCount++;
            form.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            form.Controls.Add(new Label { Text = title, AutoSize = true, Anchor = AnchorStyles.Left }, 0, index);
            form.Controls.Add(input, 1, index);
            if (filter is not null && input is TextBox box)
            {
                var select = new Button { Text = "选择…", AutoSize = true };
                select.Click += (_, _) =>
                {
                    var selectedFilter = input == source && sourceFormat.SelectedItem is Target { Extension.Length: > 0 } selected
                        ? $"点读包 (*.{selected.Extension})|*.{selected.Extension}"
                        : filter;
                    using var open = new OpenFileDialog { Title = title, Filter = selectedFilter };
                    if (open.ShowDialog(this) == DialogResult.OK) box.Text = open.FileName;
                };
                form.Controls.Add(select, 2, index);
            }
        }

        Row("源格式", sourceFormat);
        Row("源点读包", source, "点读包|*.penpkg;*.bnl;*.bnf;*.nob;*.nod;*.gmv;*.bxl;*.dab;*.dar;*.das;*.unb");
        Row("目标格式", target);
        Row("目标模板（按格式需要）", template, "模板|*.bnl;*.bnf;*.nod;*.gmv;*.bxl");
        Row("源 GMV 模板（可选）", sourceTemplate, "GMV|*.gmv");
        Row("点读码映射（可选）", oidMap, "JSON|*.json");
        Row("封面点读码（可选）", cover);
        Row("本地书号（可选）", bookID);
        Row("", allowLossy);
        form.Controls.Add(status, 0, form.RowCount++);
        form.SetColumnSpan(status, 3);
        form.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        var buttons = new FlowLayoutPanel { Dock = DockStyle.Fill, AutoSize = true, FlowDirection = FlowDirection.RightToLeft };
        buttons.Controls.AddRange([convert, showFolder, close]);
        form.Controls.Add(buttons, 0, form.RowCount++);
        form.SetColumnSpan(buttons, 3);
        Controls.Add(form);
        AcceptButton = convert;
        CancelButton = close;
        target.SelectedIndexChanged += (_, _) => template.Clear();
        sourceFormat.SelectedIndexChanged += (_, _) => sourceTemplate.Clear();
        source.TextChanged += (_, _) => sourceTemplate.Clear();
        convert.Click += async (_, _) => await SaveAsync();
        showFolder.Click += (_, _) =>
        {
            if (outputFolder is not null) Process.Start(new ProcessStartInfo(outputFolder) { UseShellExecute = true });
        };
        FormClosing += (_, args) => { if (busy) args.Cancel = true; };
    }

    private async Task SaveAsync()
    {
        if (busy || target.SelectedItem is not Target format) return;
        if (!File.Exists(source.Text))
        {
            status.Text = "请先选择要转换的点读包。";
            return;
        }
        var chosenTemplate = template.Text;
        if (chosenTemplate.Length == 0 && format.ID is ("bnl" or "bnf"))
            chosenTemplate = Path.Combine(AppContext.BaseDirectory, "Resources", $"target.{format.Extension}");
        var name = format.ID == "nob" && uint.TryParse(cover.Text, out var oid)
            ? oid.ToString()
            : Path.GetFileNameWithoutExtension(source.Text) + "-转换";
        using var save = new SaveFileDialog
        {
            Title = "保存跨品牌转换结果",
            Filter = $"点读包 (*.{format.Extension})|*.{format.Extension}",
            DefaultExt = format.Extension,
            FileName = $"{name}.{format.Extension}",
            OverwritePrompt = false,
        };
        if (save.ShowDialog(this) != DialogResult.OK) return;
        List<string> args = ["convert-as", source.Text, format.ID, save.FileName];
        void Add(string flag, string value)
        {
            if (value.Length == 0) return;
            args.Add(flag);
            args.Add(value);
        }
        Add("--template", chosenTemplate);
        if (sourceFormat.SelectedItem is Target sourceType) Add("--source-format", sourceType.ID);
        Add("--source-template", sourceTemplate.Text);
        Add("--oid-map", oidMap.Text);
        Add("--cover", cover.Text.Trim());
        Add("--book-id", bookID.Text.Trim());
        if (allowLossy.Checked) args.Add("--allow-lossy");
        busy = true;
        convert.Enabled = close.Enabled = showFolder.Enabled = false;
        status.Text = "正在转换并回读校验…";
        try
        {
            await runConverter(args);
            outputFolder = Path.GetDirectoryName(save.FileName);
            showFolder.Enabled = outputFolder is not null;
            status.Text = "转换完成。保存目录内有点读包和转换报告。";
        }
        catch (Exception error)
        {
            status.Text = "转换未完成。";
            MessageBox.Show(this, error.Message, Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
        finally
        {
            busy = false;
            convert.Enabled = close.Enabled = true;
        }
    }
}
