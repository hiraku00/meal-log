import SwiftUI

struct ConnectionView: View {
    @Environment(AppModel.self) private var model
    @State private var baseURL = ""
    @State private var clientId = ""
    @State private var clientSecret = ""
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                Text("Mac で scripts/push_connection.sh を実行すると、次にアプリを開いたときに入ります。手で入れることもできます。")
                    .font(.footnote)
            }
            if let current = model.credentials {
                Section("いまの接続") {
                    LabeledContent("サーバー", value: current.baseURL.host() ?? "")
                    LabeledContent("client id（末尾）", value: String(current.clientId.suffix(12)))
                }
            }
            Section("入れ直す") {
                TextField("https://…", text: $baseURL).keyboardType(.URL)
                TextField("Client ID", text: $clientId)
                SecureField("Client Secret", text: $clientSecret)
                Button("保存して接続を確かめる") { save() }
                    .disabled(baseURL.isEmpty || clientId.isEmpty || clientSecret.isEmpty)
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            if let message { Section { Text(message) } }
        }
        .navigationTitle("接続")
    }

    private func save() {
        guard let credentials = Credentials(baseURL: baseURL, clientId: clientId, clientSecret: clientSecret) else {
            message = "https の URL と、Client ID・Secret を入れてください。"
            return
        }
        do {
            try model.save(credentials)
            clientSecret = ""
            message = "保存しました。"
        } catch {
            message = "保存できませんでした。"
        }
    }
}
