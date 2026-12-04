import SwiftUI

/// 場所の入力（記録と確認の画面で共通）
struct PlaceValue: Equatable {
    var kind: PlaceKind
    var name = ""
    var url = ""
}

struct PlaceFields: View {
    @Environment(AppModel.self) private var model
    @Binding var value: PlaceValue

    /// 新しいリンクを貼ったら、読めた店名に入れ替える。前の名前は戻せるように覚えておく
    @State private var previousName: String?
    @State private var linkNote: String?
    @State private var initialURL: String?

    var body: some View {
        let places = model.model?.recentPlaces ?? []
        if !places.isEmpty {
            ScrollView(.horizontal) {
                HStack {
                    ForEach(places, id: \.self) { candidate in
                        let selected = value.name == candidate.name
                        Button(candidate.name) {
                            value.name = selected ? "" : candidate.name
                            value.url = selected ? "" : candidate.url
                            initialURL = value.url
                            previousName = nil
                        }
                        .buttonStyle(.bordered)
                        .tint(selected ? Color.accentColor : Color.secondary)
                    }
                }
            }
        }
        TextField("店の名前", text: $value.name)
        HStack {
            TextField("地図の URL（任意）", text: $value.url)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            PasteButton(payloadType: String.self) { texts in value.url = texts.first ?? "" }
                .labelStyle(.iconOnly)
        }
        .onAppear { if initialURL == nil { initialURL = value.url } }
        .task(id: value.url) { await readLink() }
        if let linkNote { Text(linkNote).font(.caption).foregroundStyle(.secondary) }
        if let previous = previousName {
            Button("元の名前「\(previous)」に戻す") {
                value.name = previous
                previousName = nil
                linkNote = nil
            }
            .font(.caption)
        }
        if !value.url.isEmpty && PlaceURL.extract(value.url) == nil {
            Text("http(s) で始まる500字までの URL を入れてください").font(.caption).foregroundStyle(.red)
        }
    }

    /// 入力が止まってから1回だけ読む。開いたときの URL と、最近の店の URL は読まない
    private func readLink() async {
        linkNote = nil
        if value.url != initialURL { previousName = nil }
        guard value.url != initialURL, PlaceURL.extract(value.url) != nil, let client = model.client else { return }
        do {
            try await Task.sleep(for: .milliseconds(700))
            linkNote = "店名を読み取り中…"
            let result = try await client.placeLink(text: value.url)
            if let name = result.name {
                if !value.name.isEmpty && value.name != name { previousName = value.name }
                value.name = name
                linkNote = "リンクから店名を入れました"
            } else {
                linkNote = "店名は読み取れませんでした。入力してください"
            }
        } catch {
            if !Task.isCancelled { linkNote = "リンクを読めませんでした（店名は手で入れられます）" }
        }
    }
}
