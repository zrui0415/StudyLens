import SwiftUI
import Security

enum Credentials {
    private static let service = (Bundle.main.bundleIdentifier ?? "StudyLens") + ".answer"
    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrAccount as String: account,
         kSecAttrService as String: service]
    }

    static func read(_ account: String) throws -> String? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        let code = SecItemCopyMatching(q as CFDictionary, &found)
        if code == errSecItemNotFound { return nil }
        guard code == errSecSuccess, let data = found as? Data else { throw AnswerError.storage(code) }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ value: String, account: String) throws {
        let q = query(account)
        let fields: [String: Any] = [kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var code = SecItemUpdate(q as CFDictionary, fields as CFDictionary)
        if code == errSecItemNotFound {
            code = SecItemAdd(q.merging(fields) { _, new in new } as CFDictionary, nil)
        }
        guard code == errSecSuccess else { throw AnswerError.storage(code) }
    }

    static func remove(_ account: String) throws {
        let code = SecItemDelete(query(account) as CFDictionary)
        guard code == errSecSuccess || code == errSecItemNotFound else { throw AnswerError.storage(code) }
    }
}

extension AISettings {
    private static let settingsKey = "answerSettings.v1"
    static func load() -> AISettings {
        guard let data = UserDefaults.standard.data(forKey: settingsKey),
              let value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return value
    }
    func save() throws {
        UserDefaults.standard.set(try JSONEncoder().encode(self), forKey: Self.settingsKey)
    }
    func makeRequest(_ question: String, newKey: String = "") throws -> URLRequest {
        let token = newKey.isEmpty ? (try Credentials.read(keyID()) ?? "") : newKey
        return try AnswerService.request(settings: self, key: token, question: question)
    }
}

struct AIOptions: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: AISettings
    let onSave: (AISettings) -> Void
    @State private var secret = ""
    @State private var saved = false
    @State private var result = ""
    @State private var success = false
    @State private var checking = false
    @State private var job: Task<Void, Never>?
    @State private var confirmDelete = false
    @State private var original: AISettings

    init(settings: AISettings, onSave: @escaping (AISettings) -> Void) {
        _draft = State(initialValue: settings)
        _original = State(initialValue: settings)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("识别后自动答题", isOn: $draft.enabled)
                    Picker("答案显示时长", selection: $draft.seconds) {
                        ForEach([3, 6, 10, 15, 30], id: \.self) { s in Text("\(s) 秒").tag(s) }
                    }
                } footer: {
                    Text("开启并保存后，每次识别会将筛选出的文字发给下方服务，可能包含同屏内容。不会上传图片。答案会出现在灵动岛和锁屏实时活动中。")
                }
                Section("服务和模型") {
                    Picker("服务", selection: $draft.custom) {
                        Text("DeepSeek").tag(false)
                        Text("自定义").tag(true)
                    }.pickerStyle(.segmented)
                    if draft.custom {
                        TextField("https://服务地址/v1", text: $draft.customURL)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        TextField("模型 ID", text: $draft.customModel)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    } else {
                        Picker("模型", selection: $draft.deepModel) {
                            Text("DeepSeek Flash").tag("deepseek-flash")
                            Text("DeepSeek V4 Pro").tag("deepseek-v4-pro")
                        }
                    }
                    if let url = try? draft.endpoint() {
                        Text(url.absoluteString).font(.caption.monospaced()).foregroundStyle(.secondary)
                    } else {
                        Text("支持兼容 Chat Completions 的 HTTPS 地址，可填基础地址或完整接口。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    SecureField(saved ? "已保存，留空沿用原密钥" : "输入 API Key", text: $secret)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().privacySensitive()
                    if saved {
                        Button("删除此接口的密钥", role: .destructive) { confirmDelete = true }
                    }
                    if !draft.custom {
                        Link("在 DeepSeek 创建 API Key", destination: URL(string: "https://platform.deepseek.com/api_keys")!)
                    }
                } header: {
                    Text("API 密钥")
                } footer: {
                    Text("密钥只存入本机钥匙串，按接口隔离。请先核对服务地址，再输入密钥。")
                }
                Section {
                    Button { check() } label: {
                        HStack {
                            Label("测试连接", systemImage: "network")
                            Spacer()
                            if checking { ProgressView() }
                        }
                    }
                    if !result.isEmpty {
                        Text(result).font(.subheadline).foregroundStyle(success ? Color.teal : Color.red)
                    }
                } footer: {
                    Text("测试会向所选接口发送一道 1 + 1 的样题，可能产生少量费用。仅在允许使用辅助工具时开启。")
                }
            }
            .disabled(checking)
            .navigationTitle("AI 设置").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { persist() }.disabled(checking)
                }
            }
            .onAppear { refresh() }
            .onChange(of: draft.custom) { _, _ in refresh() }
            .onChange(of: draft.customURL) { _, _ in refresh() }
            .onChange(of: draft.model) { _, _ in result = "" }
            .onChange(of: secret) { _, _ in result = "" }
            .onDisappear { job?.cancel(); secret = "" }
            .confirmationDialog("从钥匙串删除当前接口的密钥？", isPresented: $confirmDelete) {
                Button("删除密钥", role: .destructive) { erase() }
            }
        }.tint(Color(red: 0.02, green: 0.42, blue: 0.38))
    }

    private func refresh() {
        secret = ""
        result = ""
        saved = false
        guard let id = try? draft.keyID() else { return }
        do { saved = try Credentials.read(id) != nil }
        catch { failure(error) }
    }

    private func failure(_ error: Error) {
        success = false
        result = error.localizedDescription
    }

    private func erase() {
        do {
            let id = try draft.keyID()
            try Credentials.remove(id)
            if (try? original.keyID()) == id {
                original.enabled = false
                try original.save()
                onSave(original)
            }
            draft.enabled = false
            refresh()
        } catch { failure(error) }
    }

    private func persist() {
        do {
            let key = secret.trimmingCharacters(in: .whitespacesAndNewlines)
            if draft.custom || draft.enabled || !key.isEmpty { try draft.validate() }
            if draft.enabled || !key.isEmpty {
                _ = try draft.makeRequest(AnswerService.probe, newKey: key)
                if !key.isEmpty { try Credentials.write(key, account: draft.keyID()) }
            }
            if !draft.custom {
                draft.customURL = original.customURL
                draft.customModel = original.customModel
            }
            try draft.save()
            onSave(draft)
            dismiss()
        } catch { failure(error) }
    }

    private func check() {
        do {
            let request = try draft.makeRequest(AnswerService.probe, newKey: secret)
            checking = true
            result = ""
            job = Task { @MainActor in
                defer { checking = false }
                do {
                    let answer = try await AnswerService.answer(request)
                    guard !Task.isCancelled else { return }
                    success = answer == "B"
                    result = success ? "连接正常，样题回答正确。记得开启自动答题并保存。" : "接口已响应，但样题结果有误。请检查模型。"
                } catch { if !Task.isCancelled { failure(error) } }
            }
        } catch { failure(error) }
    }
}
