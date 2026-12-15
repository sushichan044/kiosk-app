import SwiftUI

struct SettingsView: View {
    @State private var address: String
    @State private var seconds: String
    @State private var orientation: KioskOrientation
    private let canCancel: Bool
    private let onFinish: (KioskSettings?) -> Void

    init(settings: KioskSettings, onFinish: @escaping (KioskSettings?) -> Void) {
        address = settings.address
        seconds = String(settings.refreshSeconds)
        orientation = settings.orientation
        canCancel = settings.url != nil
        self.onFinish = onFinish
    }

    private var validatedSettings: KioskSettings? {
        guard let interval = Int(seconds) else { return nil }
        return KioskSettings(address: address, refreshSeconds: interval, orientation: orientation)
    }

    var body: some View {
        Form {
            AddressSection(address: $address)
            RefreshIntervalSection(seconds: $seconds)
            OrientationSection(orientation: $orientation)
            Section {
                let changes = validatedSettings
                Button("保存して表示") {
                    if let changes { onFinish(changes) }
                }
                .disabled(changes == nil)

                if canCancel {
                    Button("キャンセル", role: .cancel) { onFinish(nil) }
                }
            }
        }
    }
}

private struct AddressSection: View {
    @Binding var address: String

    var body: some View {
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
    }
}

private struct RefreshIntervalSection: View {
    @Binding var seconds: String

    var body: some View {
        Section {
            TextField("秒", text: $seconds)
                .keyboardType(.numberPad)
                .accessibilityLabel("更新間隔（秒）")
        } header: {
            Text("自動更新")
        } footer: {
            Text("更新間隔を 15〜86,400 秒の範囲で指定できます。")
        }
    }
}

private struct OrientationSection: View {
    @Binding var orientation: KioskOrientation

    var body: some View {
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
    }
}
