import SwiftUI

// Only the presentation changes. Copy, history and follow-up requests keep the original string.
struct Answer: View, Equatable {
    let text: String

    var body: some View {
        let blocks = AnswerBlock.parse(text)
        VStack(alignment: .leading, spacing: 9) {
            ForEach(blocks) { block in
                content(block)
                    .padding(.leading, CGFloat(block.depth) * 16)
                    .padding(.top, block.heading > 0 && block.id != blocks.first?.id ? 9 : 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .font(.system(size: 15)).lineSpacing(4).textSelection(.enabled).tint(.brand)
    }

    @ViewBuilder private func content(_ block: AnswerBlock) -> some View {
        if block.divider {
            Divider()
        } else if !block.rows.isEmpty {
            AnswerTable(rows: block.rows)
        } else if let language = block.code {
            VStack(alignment: .leading, spacing: 6) {
                if !language.isEmpty { Text(language).font(.caption).foregroundStyle(Color.quiet) }
                ScrollView(.horizontal) {
                    Text(block.text).font(.system(size: 13, design: .monospaced)).fixedSize()
                }
            }
            .padding(12).background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let checked = block.checked {
                    Image(systemName: checked ? "checkmark.square.fill" : "square").foregroundStyle(Color.brand)
                        .accessibilityLabel(checked ? tr("완료", "Done") : tr("할 일", "To do"))
                } else if let marker = block.marker {
                    Text(marker).foregroundStyle(Color.brand).monospacedDigit()
                }
                Text(block.text)
                    .font(block.heading == 0 ? .system(size: 15) : .system(size: block.heading == 1 ? 21 : block.heading == 2 ? 18 : 16, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, block.quote ? 12 : 0)
            .overlay(alignment: .leading) {
                if block.quote { Capsule().fill(Color.brand.opacity(0.45)).frame(width: 3) }
            }
        }
    }
}

private struct AnswerTable: View {
    let rows: [[AttributedString]]

    var body: some View {
        let widths = rows[0].indices.map { column in
            let count = rows.map { $0[column].characters.count }.max() ?? 0
            return CGFloat(min(260, max(76, count * 13 + 22)))
        }
        ScrollView(.horizontal) {
            Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(rows.indices, id: \.self) { row in
                    GridRow {
                        ForEach(widths.indices, id: \.self) { column in
                            Text(rows[row][column])
                                .font(.system(size: 14, weight: row == 0 ? .semibold : .regular))
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 10).padding(.vertical, 8)
                                .frame(width: widths[column], alignment: .leading)
                        }
                    }
                    .background(Color.primary.opacity(row == 0 ? 0.07 : row.isMultiple(of: 2) ? 0.03 : 0))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.line))
        }
    }
}

// Foundation identifies lists, fenced code and table cells before any inline styling.
private struct AnswerBlock: Identifiable {
    let id: Int
    var text = AttributedString()
    var heading = 0
    var code: String?
    var marker: String?
    var checked: Bool?
    var depth = 0
    var quote = false
    var divider = false
    var rows = [[AttributedString]]()

    static func parse(_ raw: String) -> [Self] {
        let fallback = [Self(id: 0, text: AttributedString(raw))]
        guard let parsed = try? AttributedString(markdown: raw), !parsed.characters.isEmpty else { return fallback }
        var blocks = [Self]()
        var listed = Set<Int>()
        for (intent, range) in parsed.runs[\.presentationIntent] {
            guard let parts = intent?.components, let first = parts.first else { return fallback }
            var block = Self(id: first.identity, text: AttributedString(parsed[range]))
            var item: (id: Int, ordinal: Int)?
            var row = 0
            var column = 0
            var cell = false
            for part in parts {
                switch part.kind {
                case .header(let level): block.heading = level
                case .thematicBreak: block.divider = true
                case .blockQuote: block.quote = true
                case .codeBlock(let language):
                    block.code = language ?? ""
                    if block.text.characters.last == "\n" { block.text.characters.removeLast() }
                case .listItem(let ordinal):
                    if item == nil { item = (part.identity, ordinal) }
                    else { block.depth += 1 }
                case .unorderedList, .orderedList:
                    if let item, listed.insert(item.id).inserted {
                        if case .orderedList = part.kind { block.marker = "\(item.ordinal)." }
                        else { block.marker = "•" }
                        let prefix = String(block.text.characters.prefix(4)).lowercased()
                        if prefix == "[ ] " || prefix == "[x] " {
                            block.checked = prefix == "[x] "
                            block.text.characters.removeFirst(4)
                        }
                    }
                case .tableCell(let index): column = index
                case .tableRow(let index): row = index
                case .table(let columns):
                    guard columns.indices.contains(column), columns.count <= 128, row < 10000 else { return fallback }
                    if blocks.last?.id != part.identity { blocks.append(Self(id: part.identity)) }
                    let index = blocks.count - 1
                    while blocks[index].rows.count <= row {
                        blocks[index].rows.append(Array(repeating: AttributedString(), count: columns.count))
                    }
                    blocks[index].rows[row][column] = inline(block.text)
                    cell = true
                default: break
                }
            }
            if !cell {
                if block.code == nil { block.text = inline(block.text) }
                else { block.text.presentationIntent = nil }
                blocks.append(block)
            }
        }
        return blocks
    }

    private static func inline(_ source: AttributedString) -> AttributedString {
        var output = AttributedString()
        for run in source.runs {
            var part = AttributedString(source[run.range])
            part.presentationIntent = nil
            part.imageURL = nil
            let flags = run.inlinePresentationIntent ?? []
            if flags.contains(.softBreak) || flags.contains(.lineBreak) ||
                (flags.contains(.inlineHTML) && ["<br>", "<br/>", "<br />"].contains(String(part.characters).lowercased())) {
                part = AttributedString("\n")
            } else if flags.contains(.code) {
                part.font = Font.system(size: 14, design: .monospaced)
                part.backgroundColor = Color.primary.opacity(0.07)
            }
            if let url = run.link {
                if ["https", "http"].contains(url.scheme?.lowercased()), url.host?.isEmpty == false, url.user == nil {
                    part.foregroundColor = Color.brand
                    part.underlineStyle = .single
                } else { part.link = nil }
            }
            // CommonMark leaves **용어(설명)**을 literal when a Korean particle follows punctuation.
            if flags.isEmpty, run.link == nil, part.characters.contains("*") {
                let value = String(part.characters)
                let matches = value.matches(of: #/\*\*([^*\n]+[\p{P}\p{S}])\*\*(?=[가-힣])/#)
                for match in matches.reversed() {
                    guard let range = Range(match.range, in: part) else { continue }
                    var strong = AttributedString(String(match.1))
                    strong.inlinePresentationIntent = .stronglyEmphasized
                    part.replaceSubrange(range, with: strong)
                }
            }
            output.append(part)
        }
        return output
    }
}
