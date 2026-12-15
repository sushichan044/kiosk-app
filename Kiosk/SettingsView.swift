import SwiftUI

struct SettingsView: View {
    @State var address: String
    @State var seconds: String
    @State var orientation: KioskOrientation
    let canCancel: Bool
    let onFinish: ((url: URL, seconds: Int, orientation: KioskOrientation)?) -> Void

    var body: some View {
        Form {
            Section {
                TextField("https://example.com/dashboard", text: $address)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel("表示するURL")
            } header: {
                Text("表示するURL")
            } footer: {
                Text("HTTP または HTTPS の URL を入力してください。")
            }
            Section {
                TextField("秒", text: $seconds)
                    .keyboardType(.numberPad)
                    .accessibilityLabel("更新間隔（秒）")
            } header: {
                Text("自動更新")
            } footer: {
                Text("更新間隔を 15〜86,400 秒の範囲で指定できます。")
            }
            Section {
                Picker("画面の向き", selection: $orientation) {
                    Text("縦").tag(KioskOrientation.portrait)
                    Text("横").tag(KioskOrientation.landscape)
                }
                .pickerStyle(.segmented)
            } header: {
                Text("画面の向き")
            } footer: {
                Text("キオスク表示中の向きを固定します。")
            }
            Section {
                Button("保存して表示") {
                    if let url = Self.pageURL(from: address), let interval {
                        onFinish((url, interval, orientation))
                    }
                }
                .disabled(Self.pageURL(from: address) == nil || interval == nil)

                if canCancel {
                    Button("キャンセル", role: .cancel) { onFinish(nil) }
                }
            }
        }
    }

    private var interval: Int? {
        guard let value = Int(seconds), (15...86_400).contains(value) else { return nil }
        return value
    }

    static func pageURL(from address: String) -> URL? {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: address),
            let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
            let host = components.host, !host.isEmpty,
            components.user == nil, components.password == nil
        else { return nil }
        components.scheme = scheme
        components.host = host.lowercased()
        if components.path.isEmpty { components.path = "/" }
        if (scheme == "http" && components.port == 80) || (scheme == "https" && components.port == 443) {
            components.port = nil
        }
        return components.url
    }
}
