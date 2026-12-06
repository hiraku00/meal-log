import SwiftUI

/// 解析の「確かめたいこと」に、その場で答える。問いごとに はい・いいえ と ひとこと（両方使える）、任意で ほかに伝えること
struct QuestionSection: View {
    let questions: [String]
    let send: (_ answers: [QuestionAnswer], _ extra: String) -> Void

    @State private var choices: [String: String] = [:]
    @State private var texts: [String: String] = [:]
    @State private var extra = ""

    private var answers: [QuestionAnswer] { QuestionAnswer.compose(questions: questions, choices: choices, texts: texts) }

    var body: some View {
        Section {
            ForEach(questions, id: \.self) { question in
                VStack(alignment: .leading, spacing: 8) {
                    Text(question).font(.body.weight(.semibold))
                    HStack(spacing: 8) {
                        ForEach(["はい", "いいえ"], id: \.self) { choice in
                            choiceButton(choice, for: question)
                        }
                        TextField("ひとこと（例: 豚）", text: text(for: question))
                            .textFieldStyle(.roundedBorder)
                            .submitLabel(.done)
                    }
                }
                .padding(.vertical, 2)
            }
            TextField("ほかに伝えること（任意・メモに足します）", text: $extra, axis: .vertical)
            // 押したらすぐ送る（答えることが解析し直すことなので、確認は挟まない）
            Button {
                send(answers, extra)
            } label: {
                Label("答えて解析し直す", systemImage: "arrow.clockwise").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(answers.isEmpty)
        } header: {
            Text("確かめたいこと")
        } footer: {
            Text(answers.isEmpty ? "答えた問いだけ送ります" : "\(answers.count)/\(questions.count)問に答えました")
        }
    }

    /// 押すと選び、もう一度押すと外す。行の中で別々に押せるよう、plain のボタンにする
    private func choiceButton(_ choice: String, for question: String) -> some View {
        let selected = choices[question] == choice
        return Button {
            choices[question] = selected ? nil : choice
        } label: {
            Text(choice)
                .font(.body.weight(.bold))
                .frame(minWidth: 56, minHeight: 36)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? Color.accentColor : Color(.secondarySystemFill), in: .rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func text(for question: String) -> Binding<String> {
        Binding { texts[question] ?? "" } set: { texts[question] = String($0.prefix(100)) }
    }
}
