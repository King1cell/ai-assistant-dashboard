import SwiftUI

// Render common meeting-note formatting without loading remote content or opening links.
struct Answer: View {
    let text: String
    var body: some View {
        LazyVStack(alignment: .leading, spacing: 7) {
            let lines = text.components(separatedBy: .newlines)
            ForEach(lines.indices, id: \.self) { index in
                line(lines[index])
            }
        }.font(.system(size: 15)).lineSpacing(4).textSelection(.enabled)
    }

    @ViewBuilder private func line(_ value: String) -> some View {
        let hashes = value.prefix(while: { $0 == "#" }).count
        if value.isEmpty {
            Color.clear.frame(height: 4)
        } else if (1...6).contains(hashes) && value.dropFirst(hashes).first == " " {
            Text(inline(String(value.dropFirst(hashes + 1)))).font(.system(size: 16, weight: .semibold))
        } else if value.hasPrefix("- [ ] ") || value.hasPrefix("- [x] ") {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                let checked = value.hasPrefix("- [x] ")
                Image(systemName: checked ? "checkmark.square.fill" : "square").foregroundStyle(Color.brand)
                    .accessibilityLabel(checked ? tr("완료", "Done") : tr("할 일", "To do"))
                Text(inline(String(value.dropFirst(6))))
            }
        } else if value.hasPrefix("- ") || value.hasPrefix("* ") {
            HStack(alignment: .firstTextBaseline) {
                Text("•").foregroundStyle(Color.brand)
                Text(inline(String(value.dropFirst(2))))
            }
        } else { Text(inline(value)) }
    }

    private func inline(_ string: String) -> AttributedString {
        if string.contains("](") || string.contains("<") { return AttributedString(string) }
        return (try? AttributedString(markdown: string, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(string)
    }
}
