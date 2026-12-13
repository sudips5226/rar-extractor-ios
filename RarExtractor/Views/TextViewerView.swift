import SwiftUI

/// Shows text and code files with line numbers, simple syntax colouring and search.
struct TextViewerView: View {
    let url: URL

    @State private var lines: [String] = []
    @State private var highlighted: AttributedString?
    @State private var truncated = false
    @State private var wrap = false
    @State private var query = ""
    @AppStorage("textViewer.fontSize") private var fontSize = 13.0
    @Environment(\.dismiss) private var dismiss

    static let textExtensions: Set<String> = [
        "txt", "md", "markdown", "log", "csv", "tsv", "json", "xml", "plist", "yml", "yaml", "ini", "cfg", "conf",
        "toml", "env", "sql", "swift", "py", "js", "mjs", "ts", "tsx", "jsx", "html", "htm", "css", "scss",
        "c", "h", "cpp", "hpp", "cc", "m", "mm", "java", "kt", "kts", "go", "rs", "rb", "php", "sh", "bash", "zsh",
        "bat", "ps1", "lua", "pl", "r", "dart", "gradle", "properties", "srt", "vtt", "nfo", "diz", "gitignore",
    ]

    static func canShow(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return textExtensions.contains(ext) || (ext.isEmpty && ["readme", "license", "makefile", "dockerfile"]
            .contains(url.lastPathComponent.lowercased()))
    }

    private var matchCount: Int {
        guard !query.isEmpty else { return 0 }
        return lines.reduce(0) { $0 + $1.components(separatedBy: query).count - 1 }
    }

    var body: some View {
        NavigationStack {
            ScrollView(wrap ? .vertical : [.vertical, .horizontal]) {
                HStack(alignment: .top, spacing: 10) {
                    if !wrap {
                        Text(lineNumbers)
                            .font(.system(size: fontSize, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.trailing)
                    }
                    Text(displayText)
                        .font(.system(size: fontSize, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: !wrap, vertical: false)
                    Spacer(minLength: 0)
                }
                .padding()
                if truncated {
                    Text("Showing the first 2 MB. Share the file to open it elsewhere.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.bottom)
                }
            }
            .searchable(text: $query, prompt: "Find in file")
            .navigationTitle(url.lastPathComponent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Menu {
                        Toggle("Wrap Lines", systemImage: "text.word.spacing", isOn: $wrap)
                        Button("Bigger Text", systemImage: "plus.magnifyingglass") { fontSize = min(fontSize + 1, 28) }
                        Button("Smaller Text", systemImage: "minus.magnifyingglass") { fontSize = max(fontSize - 1, 8) }
                    } label: {
                        Label("View", systemImage: "textformat.size")
                    }
                    ShareLink(item: url)
                }
                if !query.isEmpty {
                    ToolbarItem(placement: .status) {
                        Text("\(matchCount) matches").font(.caption)
                    }
                }
            }
            .task { await load() }
        }
    }

    private var lineNumbers: String {
        (1...max(lines.count, 1)).map(String.init).joined(separator: "\n")
    }

    /// Colourised text, with search matches marked.
    private var displayText: AttributedString {
        var text = highlighted ?? AttributedString(lines.joined(separator: "\n"))
        guard !query.isEmpty else { return text }
        var searchStart = text.startIndex
        while searchStart < text.endIndex,
              let range = text[searchStart...].range(of: query, options: .caseInsensitive) {
            text[range].backgroundColor = .yellow.opacity(0.5)
            searchStart = range.upperBound
        }
        return text
    }

    private func load() async {
        let file = url
        let result = await Task.detached(priority: .userInitiated) { () -> (String, Bool) in
            let limit = 2_000_000
            guard let handle = try? FileHandle(forReadingFrom: file) else { return ("", false) }
            defer { try? handle.close() }
            let data = (try? handle.read(upToCount: limit + 1)) ?? Data()
            let isTruncated = data.count > limit
            let slice = data.prefix(limit)
            let text = String(data: slice, encoding: .utf8)
                ?? String(data: slice, encoding: .utf16)
                ?? String(data: slice, encoding: .windowsCP1252)
                ?? String(decoding: slice, as: UTF8.self)
            return (text, isTruncated)
        }.value
        lines = result.0.components(separatedBy: .newlines)
        truncated = result.1
        let ext = url.pathExtension.lowercased()
        let text = result.0
        highlighted = await Task.detached(priority: .utility) { SyntaxHighlighter.highlight(text, fileExtension: ext) }.value
    }
}

/// Lightweight colouring: comments, strings, numbers and common keywords.
enum SyntaxHighlighter {
    private static let keywords: Set<String> = [
        "func", "let", "var", "if", "else", "for", "while", "return", "class", "struct", "enum", "import", "def",
        "from", "as", "in", "of", "function", "const", "new", "true", "false", "null", "nil", "None", "True", "False",
        "public", "private", "static", "void", "int", "string", "bool", "try", "catch", "throw", "async", "await",
        "switch", "case", "break", "continue", "package", "interface", "extends", "implements", "self", "this",
        "fn", "pub", "mut", "use", "impl", "match", "elif", "lambda", "with", "yield", "export", "default",
        "SELECT", "FROM", "WHERE", "INSERT", "UPDATE", "DELETE", "CREATE", "TABLE", "JOIN", "AND", "OR", "NOT",
    ]

    static func highlight(_ text: String, fileExtension ext: String) -> AttributedString? {
        // Plain text and very large files stay uncoloured.
        guard text.utf16.count < 300_000, !["txt", "log", "csv", "tsv", "srt", "vtt", "nfo", "md", "markdown"].contains(ext)
        else { return nil }

        var output = AttributedString(text)
        let whole = NSRange(location: 0, length: (text as NSString).length)

        func paint(_ pattern: String, _ color: Color, options: NSRegularExpression.Options = []) {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return }
            for match in regex.matches(in: text, range: whole) {
                guard let stringRange = Range(match.range, in: text),
                      let range = Range(stringRange, in: output) else { continue }
                output[range].foregroundColor = color
            }
        }

        paint(#"\b\d+(\.\d+)?\b"#, .orange)
        let words = keywords.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        paint(#"\b("# + words + #")\b"#, .pink)
        if ["json", "plist", "xml", "html", "htm"].contains(ext) {
            paint(#"</?[A-Za-z][^>\s]*|/?>"#, .blue)
        }
        paint(#""(\\.|[^"\\\n])*"|'(\\.|[^'\\\n])*'"#, .red)
        if ["py", "sh", "bash", "zsh", "yml", "yaml", "rb", "toml", "conf", "cfg", "ini", "env", "r", "pl", "properties", "gitignore"].contains(ext) {
            paint(#"#.*$"#, .green, options: .anchorsMatchLines)
        } else {
            paint(#"//.*$"#, .green, options: .anchorsMatchLines)
            paint(#"/\*[\s\S]*?\*/"#, .green)
            paint(#"<!--[\s\S]*?-->"#, .green)
        }
        if ext == "sql" || ext == "lua" { paint(#"--.*$"#, .green, options: .anchorsMatchLines) }

        return output
    }
}
