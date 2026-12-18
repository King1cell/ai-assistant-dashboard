import Foundation
import CryptoKit

struct DuetMailLink: Codable, Equatable {
    enum Issue: String, Codable, Error {
        case permission, app, window, format, recipient, delivery
    }

    let channel: String
    let tag: String
    let recipient: WebDestination
    var enabled: Bool
    var checked: Date?
    var lastJobID: String?
    var issue: Issue?
}

// A Duet channel reports one entry per Gmail message, never one per conversation.
// Only the digest is forwarded. The stable Gmail ID stays out of the recipient's chat.
struct DuetMail: Equatable {
    enum Category: String, CaseIterable {
        case suggestion = "건의"
        case question = "문의"
        case apple = "애플"
        case other = "일반"

        var title: String {
            switch self {
            case .suggestion: "앱 건의"
            case .question: "앱 문의"
            case .apple: "애플 보고서"
            case .other: "기타 메일"
            }
        }
    }

    let key: String
    let category: Category
    let summary: String

    init?(line: String, tag: String) {
        let parts = line.precomposedStringWithCanonicalMapping
            .components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 4, !tag.isEmpty, parts[0] == tag,
              let category = Category(rawValue: parts[1]),
              parts[2].wholeMatch(of: #/[0-9a-fA-F]{12,32}/#) != nil, !parts[3].isEmpty else { return nil }
        let digest = SHA256.hash(data: Data(parts[2].lowercased().utf8))
        self.key = "duet-mail-" + Data(digest).base64EncodedString()
        self.category = category
        self.summary = Self.sanitized(parts[3])
    }

    private static func sanitized(_ text: String) -> String {
        // Authentication and sensitive notifications still count toward the total.
        let folded = text.precomposedStringWithCompatibilityMapping.lowercased()
        let compact = folded.filter { $0.isLetter || $0.isNumber }
        let sensitive = ["인증", "일회용", "보안코드", "비밀번호", "비번", "로그인", "복구코드",
                         "기밀", "대외비", "처방", "진단", "비밀", "신용", "송금", "결제", "전화번호",
                         "confidential", "privatekey", "passkey", "토큰", "인증서", "주민등록", "여권", "계좌", "카드번호", "의료", "진료",
                         "건강정보", "환자", "주소", "연락처", "login", "onetime",
                         "verification", "otp", "passcode", "password", "resetlink", "signin", "token",
                         "recovery", "apikey", "secret", "securitycode", "개인정보", "민감정보"]
        guard text.count <= 60, !sensitive.contains(where: compact.contains),
              !folded.contains(#/https?:|www\.|@|\d{4,}|(?:\d[ .-]*){6}|[a-z0-9_-]{24,}/#),
              !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || $0.properties.generalCategory == .format })
        else { return "보호된 메일 · Gmail에서 확인" }
        return text
    }

    // Reserve the message and insert its delivery job in the same transaction.
    static func report(_ entries: [Self], in store: Store) throws -> String? {
        let entries = try entries.filter { try store.claimNews($0.key) }
        guard !entries.isEmpty else { return nil }
        var sections = ["새 메일 \(entries.count)건"]
        for category in Category.allCases {
            let items = entries.filter { $0.category == category }
            guard !items.isEmpty else { continue }
            sections.append(([category.title + " \(items.count)건"] + items.map { "• " + $0.summary }).joined(separator: "\n"))
        }
        return sections.joined(separator: "\n\n")
    }
}
