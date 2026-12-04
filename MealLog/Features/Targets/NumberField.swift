import SwiftUI

/// 打つたびに値へ反映する数の欄（format 付きの TextField は、入力を終えるまで反映されない）。読めなければ NaN。
struct NumberField: View {
    let title: String
    @Binding var value: Double
    @State private var text = ""

    var body: some View {
        LabeledContent(title) {
            TextField(title, text: $text)
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.trailing)
        }
        .onAppear { text = Self.string(value) }
        .onChange(of: text) { _, new in
            let parsed = Double(new.trimmingCharacters(in: .whitespaces)) ?? .nan
            if parsed != value { value = parsed }
        }
        .onChange(of: value) { _, new in
            if new.isFinite, Double(text) != new { text = Self.string(new) }
        }
    }

    private static func string(_ value: Double) -> String {
        value.isFinite ? value.formatted(.number.grouping(.never).precision(.fractionLength(0...1)).locale(Locale(identifier: "en_US_POSIX"))) : ""
    }
}
