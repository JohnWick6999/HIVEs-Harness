import AppKit
import SwiftUI
import HiveHarnessCore

/// 轻量 Markdown:标题/段落/列表/引用/代码块/分隔线。
struct HiveMarkdownView: View {
    let text: String
    var isUser: Bool = false

    private var blocks: [MarkdownBlock] {
        let parsed = MarkdownParser.parse(text)
        return parsed.isEmpty ? [.paragraph(text)] : parsed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                blockView(block)
                    .padding(.top, index == 0 ? 0 : topSpacing(block))
            }
        }
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case let .heading(level, value):
            Text(attributed(value))
                .font(.system(size: headingSize(level), weight: .bold, design: .rounded))
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

        case .paragraph(let value):
            if let table = MarkdownTableParser.parse(value) {
                MarkdownTableView(table: table)
            } else {
                Text(attributed(value))
                    .font(.system(.body, design: .rounded))
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }

        case .bullet(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Circle()
                            .fill(HiveTheme.amber)
                            .frame(width: 4, height: 4)
                            .padding(.top, 6)
                        Text(attributed(item))
                            .font(.system(.body, design: .rounded))
                            .lineSpacing(2)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

        case .ordered(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text("\(index + 1).")
                            .font(.system(.caption, design: .rounded).weight(.semibold))
                            .foregroundStyle(HiveTheme.amberDeep)
                            .frame(width: 18, alignment: .trailing)
                        Text(attributed(item))
                            .font(.system(.body, design: .rounded))
                            .lineSpacing(2)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

        case .quote(let value):
            HStack(alignment: .top, spacing: 9) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(HiveTheme.amber.opacity(0.6))
                    .frame(width: 3)
                Text(attributed(value))
                    .font(.system(.callout, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .textSelection(.enabled)
            }
            .padding(.vertical, 2)

        case let .code(language, code):
            HiveCodeBlock(language: language, code: code)

        case .divider:
            Rectangle()
                .fill(HiveTheme.hairline)
                .frame(height: 1)
                .padding(.vertical, 2)
        }
    }

    private func attributed(_ value: String) -> AttributedString {
        (try? AttributedString(
            markdown: value,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(value)
    }

    private func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: return 24
        case 2: return 20
        case 3: return 17
        case 4: return 15
        default: return 14
        }
    }

    private func topSpacing(_ block: MarkdownBlock) -> CGFloat {
        switch block {
        case .heading(let level, _): return level <= 2 ? 7 : 4
        case .divider: return 3
        default: return 0
        }
    }
}

private struct MarkdownTableView: View {
    let table: MarkdownTable

    private var columnWidths: [CGFloat] {
        table.headers.indices.map { index in
            var longest = displayLength(table.headers[index])
            for row in table.rows where index < row.count {
                longest = max(longest, displayLength(row[index]))
            }
            return min(300, max(84, CGFloat(longest) * 7 + 20))
        }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(spacing: 0) {
                row(table.headers, header: true)
                ForEach(Array(table.rows.enumerated()), id: \.offset) { _, values in
                    row(values, header: false)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(HiveTheme.hairline, lineWidth: 1)
            )
        }
        .frame(maxWidth: 760, alignment: .leading)
    }

    private func row(_ values: [String], header: Bool) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(table.headers.indices), id: \.self) { index in
                cell(index < values.count ? values[index] : "", header: header, index: index)
            }
        }
    }

    private func cell(_ value: String, header: Bool, index: Int) -> some View {
        Text(inline(value))
            .font(.system(header ? .caption : .caption2, design: .rounded))
            .fontWeight(header ? .semibold : .regular)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .frame(width: columnWidths[index], alignment: .leading)
            .background(header ? Color.primary.opacity(0.055) : Color.clear)
            .overlay(alignment: .trailing) {
                Rectangle().fill(HiveTheme.hairline).frame(width: 1)
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(HiveTheme.hairline).frame(height: 1)
            }
            .textSelection(.enabled)
    }

    private func displayLength(_ value: String) -> Int {
        value.unicodeScalars.reduce(0) { total, scalar in
            let value = scalar.value
            let wide = (0x1100...0x115F).contains(value)
                || (0x2E80...0xA4CF).contains(value)
                || (0xAC00...0xD7A3).contains(value)
                || (0xF900...0xFAFF).contains(value)
                || (0xFE10...0xFE19).contains(value)
                || (0xFE30...0xFE6F).contains(value)
                || (0xFF00...0xFF60).contains(value)
                || (0xFFE0...0xFFE6).contains(value)
            return total + (wide ? 2 : 1)
        }
    }

    private func inline(_ value: String) -> AttributedString {
        (try? AttributedString(
            markdown: value,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(value)
    }
}

private struct HiveCodeBlock: View {
    let language: String
    let code: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.caption2)
                    .foregroundStyle(HiveTheme.amberDeep)
                Text(language.isEmpty ? "code" : language)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        copied = false
                    }
                } label: {
                    Label(copied ? L10n.t("已复制", "Copied") : L10n.t("复制", "Copy"), systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption2)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.035))

            ScrollView(.horizontal, showsIndicators: false) {
                Text(code.isEmpty ? " " : code)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(HiveTheme.hairline, lineWidth: 1)
        )
        .frame(maxWidth: 720, alignment: .leading)
    }
}
