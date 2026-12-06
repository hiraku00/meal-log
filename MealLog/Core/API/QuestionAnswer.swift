import Foundation

/// 解析の「確かめたいこと」への本人の答え。メモとは別に持ち、解析し直すときに解析へ渡す（dashboard の `meals.analysis_answers`）
struct QuestionAnswer: Codable, Hashable, Sendable {
    var question: String
    var answer: String

    /// はい・いいえ と、ひとことを1つの答えにする（「いいえ」+「豚」→「いいえ、豚」）。答えの無い問いは送らない
    static func compose(questions: [String], choices: [String: String], texts: [String: String]) -> [QuestionAnswer] {
        questions.compactMap { question in
            let parts = [choices[question] ?? "", (texts[question] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)].filter { !$0.isEmpty }
            return parts.isEmpty ? nil : QuestionAnswer(question: question, answer: String(parts.joined(separator: "、").prefix(200)))
        }
    }

    /// ほかに伝えることを、メモの終わりに足す（Web と同じ。300字まで）
    static func memo(_ memo: String, adding extra: String) -> String {
        let extra = extra.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let base = memo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !extra.isEmpty else { return String(memo.prefix(300)) }
        guard !base.isEmpty else { return String(extra.prefix(300)) }
        let trimmed = base.hasSuffix("。") || base.hasSuffix(".") ? String(base.dropLast()) : base
        return String("\(trimmed)。\(extra)".prefix(300))
    }
}
