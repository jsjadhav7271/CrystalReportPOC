using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using CrystalDecisions.CrystalReports.Engine;
using CrystalDecisions.Shared;
using Ras = CrystalDecisions.ReportAppServer.DataDefModel;

namespace ReportDefinitionExport
{
    // Writes a deterministic, review-only text description of a Crystal Reports .rpt file.
    // The output cannot be converted back into an .rpt file.
    internal static class Program
    {
        private const int ExitUsage = 1;
        private const int ExitSavedData = 2;
        private const int ExitFailure = 3;

        private static int Main(string[] args)
        {
            bool allowSavedData = args.Contains("--allow-saved-data");
            string[] paths = args.Where(a => a != "--allow-saved-data").ToArray();
            if (paths.Length != 2)
            {
                Console.Error.WriteLine("Usage: ReportDefinitionExport <input.rpt> <output.txt> [--allow-saved-data]");
                return ExitUsage;
            }

            string input = Path.GetFullPath(paths[0]);
            string output = Path.GetFullPath(paths[1]);
            var lines = new List<string>();

            try
            {
                using (var report = new ReportDocument())
                {
                    report.Load(input, OpenReportMethod.OpenReportByTempCopy);
                    try
                    {
                        if (report.HasSavedData && !allowSavedData)
                        {
                            Console.Error.WriteLine(input + " contains saved data. Clear File > Save Data with Report and save again.");
                            return ExitSavedData;
                        }

                        lines.Add("# Generated review file. Do not edit. The .rpt file is the source of truth.");
                        lines.Add("Source.SHA256: " + Sha256(input));
                        lines.Add("Report.HasSavedData: " + report.HasSavedData);
                        lines.Add("Report.SaveDataWithReport: " + report.ReportOptions.EnableSaveDataWithReport);
                        lines.Add("Print.PaperSize: " + report.PrintOptions.PaperSize);
                        lines.Add("Print.Orientation: " + report.PrintOptions.PaperOrientation);

                        Describe(report, report.ReportClientDocument.DatabaseController.Database.Tables, "", lines);

                        foreach (ReportDocument sub in report.Subreports.Cast<ReportDocument>().OrderBy(s => s.Name, StringComparer.Ordinal))
                        {
                            var client = report.ReportClientDocument.SubreportController.GetSubreport(sub.Name);
                            Describe(sub, client.DatabaseController.Database.Tables, "Subreport[" + sub.Name + "].", lines);
                        }
                    }
                    finally
                    {
                        report.Close();
                    }
                }

                Directory.CreateDirectory(Path.GetDirectoryName(output));
                File.WriteAllText(output, string.Join("\n", lines) + "\n", new UTF8Encoding(false));
                return 0;
            }
            catch (Exception ex)
            {
                Console.Error.WriteLine("Failed to export " + input + ": " + ex.Message);
                return ExitFailure;
            }
        }

        private static void Describe(ReportDocument report, Ras.Tables tables, string prefix, List<string> lines)
        {
            // Connection details are deliberately omitted so credentials never reach the review file.
            foreach (Ras.Table table in tables.Cast<Ras.Table>().OrderBy(t => t.Alias, StringComparer.Ordinal))
            {
                string key = prefix + "Table[" + table.Alias + "]";
                lines.Add(key + ".Name: " + table.Name);
                var command = table as Ras.CommandTable;
                if (command != null)
                {
                    Block(lines, key + ".Command", command.CommandText);
                }
                foreach (Ras.Field field in table.DataFields.Cast<Ras.Field>().OrderBy(f => f.Name, StringComparer.Ordinal))
                {
                    lines.Add(key + ".Field[" + field.Name + "]: " + field.Type);
                }
            }

            DataDefinition data = report.DataDefinition;
            Block(lines, prefix + "RecordSelection", data.RecordSelectionFormula);
            Block(lines, prefix + "GroupSelection", data.GroupSelectionFormula);

            int index = 0;
            foreach (Group group in data.Groups)
            {
                lines.Add(prefix + "Group[" + index++ + "]: " + group.ConditionField.FormulaName);
            }

            index = 0;
            foreach (SortField sort in data.SortFields)
            {
                string direction;
                try { direction = sort.SortDirection.ToString(); }
                catch (NotSupportedException) { direction = "n/a"; }
                lines.Add(prefix + "Sort[" + index++ + "]: " + sort.Field.FormulaName + " " + direction);
            }

            foreach (FormulaFieldDefinition formula in data.FormulaFields.Cast<FormulaFieldDefinition>().OrderBy(f => f.FormulaName, StringComparer.Ordinal))
            {
                Block(lines, prefix + "Formula[" + formula.FormulaName + "]", formula.Text);
            }

            foreach (ParameterFieldDefinition parameter in data.ParameterFields.Cast<ParameterFieldDefinition>().OrderBy(p => p.FormulaName, StringComparer.Ordinal))
            {
                lines.Add(prefix + "Parameter[" + parameter.FormulaName + "]: " + parameter.ValueType + " prompt=" + OneLine(parameter.PromptText));
            }

            foreach (SQLExpressionFieldDefinition sql in data.SQLExpressionFields.Cast<SQLExpressionFieldDefinition>().OrderBy(f => f.FormulaName, StringComparer.Ordinal))
            {
                Block(lines, prefix + "SqlExpression[" + sql.FormulaName + "]", sql.Text);
            }

            foreach (Section section in report.ReportDefinition.Sections)
            {
                string key = prefix + "Section[" + section.Name + "]";
                lines.Add(key + ": height=" + Num(section.Height) + " suppress=" + section.SectionFormat.EnableSuppress);
                foreach (ReportObject obj in section.ReportObjects.Cast<ReportObject>().OrderBy(o => o.Name, StringComparer.Ordinal))
                {
                    string objectKey = key + "." + obj.Kind + "[" + obj.Name + "]";
                    lines.Add(objectKey + ": left=" + Num(obj.Left) + " top=" + Num(obj.Top) +
                              " width=" + Num(obj.Width) + " height=" + Num(obj.Height) +
                              " suppress=" + obj.ObjectFormat.EnableSuppress);
                    var text = obj as TextObject;
                    if (text != null)
                    {
                        lines.Add(objectKey + ".Text: " + OneLine(text.Text));
                    }
                    var fieldObject = obj as FieldObject;
                    if (fieldObject != null && fieldObject.DataSource != null)
                    {
                        lines.Add(objectKey + ".Source: " + fieldObject.DataSource.FormulaName);
                    }
                }
            }
        }

        private static void Block(List<string> lines, string key, string value)
        {
            if (string.IsNullOrEmpty(value))
            {
                return;
            }
            lines.Add(key + ":");
            foreach (string line in value.Replace("\r\n", "\n").Replace('\r', '\n').Split('\n'))
            {
                lines.Add("    " + line.TrimEnd());
            }
        }

        private static string OneLine(string value)
        {
            return value == null ? "" : value.Replace("\r\n", "\\n").Replace("\n", "\\n").Replace("\r", "\\n");
        }

        private static string Num(int value)
        {
            return value.ToString(CultureInfo.InvariantCulture);
        }

        private static string Sha256(string path)
        {
            using (var sha = SHA256.Create())
            using (var stream = File.OpenRead(path))
            {
                return BitConverter.ToString(sha.ComputeHash(stream)).Replace("-", "").ToLowerInvariant();
            }
        }
    }
}
