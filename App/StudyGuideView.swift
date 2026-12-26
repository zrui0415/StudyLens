import SwiftUI

struct StudyGuideView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("拾题 · 文本版")
                        .font(.title2.bold())
                    Text("无需开启屏幕共享。支持本机筛选并直接发送复习题目，配合灵动岛或震动反馈查看结果。")
                        .font(.subheadline).foregroundStyle(.secondary)

                    guideSection("1. 配置 AI 接口", icon: "gearshape", steps: [
                        "在首页点击「AI 设置」，开启「启用 AI 复习解析」。",
                        "选择 DeepSeek 或自定义 HTTPS 接口，填写模型和你自己的 API Key。",
                        "点击「测试连接」，成功后保存。请勿把 API Key 填进快捷指令或分享给他人。"
                    ])
                    guideSection("2. 添加快捷指令", icon: "plus.circle", steps: [
                        "返回首页，点「添加实验版快捷指令」。",
                        "在苹果快捷指令页面核对指令内容，再确认添加。若无法打开，请检查网络和快捷指令 App。",
                        "也可自行创建屏幕文字识别或文本输入并连接「提交自学文本并显示反馈」或「直接提交自学文字并震动反馈」动作。"
                    ])
                    Image("ShortcutSetup")
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .accessibilityLabel("快捷指令配置示意图")
                    guideSection("3. 开启常驻灵动岛", icon: "switch.2", steps: [
                        "打开首页「常驻灵动岛」右侧开关，确认下方显示已开启。",
                        "打开「允许快捷指令主动提交自学文本」；修改 AI 设置后可能需要重新开启。",
                        "运行快捷指令识别文字后将直接筛选并发送，无需再次确认。"
                    ])
                    guideSection("4. 查看和结束反馈", icon: "text.bubble", steps: [
                        "未开启复习震动反馈时：选择、填空和判断题的简短反馈约 2 秒后清除，判断题使用 ✔️ 或 ✖️。",
                        "开启「启用复习震动反馈」后：非简答题将关闭在灵动岛显示答案，改由震动反馈输出；简答题依旧按原方案在灵动岛显示。",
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
