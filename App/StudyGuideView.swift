import SwiftUI

struct StudyGuideView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("拾题 · 文本版")
                        .font(.title2.bold())
                    Text("无需开启屏幕共享。请仅在允许 AI 辅助的自学场景中使用，勿提交个人隐私或受保护的内容。")
                        .font(.subheadline).foregroundStyle(.secondary)

                    guideSection("1. 配置 AI 接口", icon: "gearshape", steps: [
                        "在首页点击「AI 设置」，开启「允许手动提交复习解析」。",
                        "选择 DeepSeek 或自定义 HTTPS 接口，填写模型和你自己的 API Key。",
                        "点击「测试连接」，成功后保存。请勿把 API Key 填进快捷指令或分享给他人。"
                    ])
                    guideSection("2. 添加快捷指令", icon: "plus.circle", steps: [
                        "返回首页，点「添加拾题快捷指令」。",
                        "在苹果快捷指令页面核对指令内容，再确认添加。若无法打开，请检查网络和快捷指令 App。",
                        "在确实允许 AI 辅助的场景，也可自行创建文本输入并连接「提交自学文本并显示反馈」动作。"
                    ])
                    Image("ShortcutSetup")
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .accessibilityLabel("快捷指令配置示意图")
                    guideSection("3. 开启常驻灵动岛", icon: "switch.2", steps: [
                        "打开首页「常驻灵动岛」右侧开关，确认下方显示已开启。",
                        "打开「允许快捷指令主动提交自学文本」并确认授权；修改 AI 设置后可能需要重新授权。",
                        "主动运行快捷指令提交你有许可的自学文字，反馈会更新到已开启的活动。"
                    ])
                    guideSection("4. 查看和结束反馈", icon: "text.bubble", steps: [
                        "选择、填空和判断题的简短反馈约 2 秒后清除。判断题使用 ✔️ 或 ✖️。",
                        "简答题显示一段精简反馈，不设自动清空时间。长按灵动岛展开查看，可在首页设置展开字号。",
                        "点「关闭自学反馈」保留常驻活动；关闭「常驻灵动岛」开关结束活动。"
                    ])
                    guideSection("5. 常见问题", icon: "questionmark.circle", steps: [
                        "快捷指令提示未授权：先保存 AI 设置，再允许快捷指令主动提交。",
                        "灵动岛未开启：检查 iOS 的实时活动权限，并重新打开常驻开关。",
                        "若文本不完整或包含敏感信息，修改内容后再试；AI 回答可能有误，请核对学习资料。"
                    ])
                    Link(destination: URL(string: "https://github.com/zrui0415/StudyLens/tree/text-review-v1#readme")!) {
                        Label("查看 GitHub 图文教程", systemImage: "arrow.up.right.square")
                    }
                    .font(.headline)
                }
                .padding()
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("使用教程")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func guideSection(_ title: String, icon: String, steps: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon).font(.headline)
            ForEach(steps, id: \.self) { step in
                Text("• " + step)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
        }
    }
}
