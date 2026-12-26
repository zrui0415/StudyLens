import SwiftUI

struct StudyGuideView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("拾题实验版 · 使用教程")
                        .font(.title2.bold())
                    Text("无需屏幕共享或录屏。配合 iOS 快捷指令识别屏幕文字，在本机筛选清洗题目后直接发送给 AI，支持「灵动岛」与「震动反馈」两种模式。")
                        .font(.subheadline).foregroundStyle(.secondary)

                    guideSection("1. 配置 AI 接口", icon: "gearshape", steps: [
                        "在首页向下找到「设置 → AI 设置」，打开「启用 AI 复习解析」。",
                        "选择 DeepSeek（Flash 响应更快，或按需选 V4 Pro）或自定义兼容 Chat Completions 的 HTTPS 接口与模型 ID。",
                        "输入你自己的 API Key，点击「测试连接」验证 1+1 样题通过后，点击右上角「保存」。密钥仅存入本机钥匙串并按接口隔离。",
                        "每次修改并保存 AI 设置后，首页的「允许快捷指令主动提交自学文本」会自动关闭，记得重新打开。"
                    ])
                    guideSection("2. 一键添加配套快捷指令", icon: "plus.circle", steps: [
                        "返回首页，点击「添加快捷指令」打开苹果 iCloud 快捷指令导入页，确认添加即可使用。",
                        "快捷指令流程：获取屏幕上的文本 → 直接提交自学文字并震动反馈 → 从结果获取字典 → 获取键 waits 的字典值 → 对字典值中的每一项执行「使设备振动」并等待对应秒数。",
                        "建议在 iPhone「设置 → 辅助功能 → 触控 → 轻点背面」或「操作按钮」中绑定该快捷指令，做题时即可一键识屏直发。"
                    ])
                    guideSection("3. 开启常驻灵动岛与权限", icon: "switch.2", steps: [
                        "打开首页「灵动岛」中的「常驻灵动岛」开关，确认下方状态显示「已开启」。",
                        "打开首页底部「快捷指令自学模式」中的「允许快捷指令主动提交自学文本」。",
                        "如果题目页面带有姓名、学号或水印文字，可在首页「隐私过滤」中每行填写一个屏蔽词，本机筛选时会自动剔除。"
                    ])
                    guideSection("4. 灵动岛与震动反馈规则", icon: "waveform.path", steps: [
                        "关闭「启用复习震动反馈」（灵动岛模式）：选择、判断、填空题在灵动岛显示精简答案约 2 秒后自动清空；简答题在灵动岛常显一段核心要点，不设自动清空。",
                        "开启「启用复习震动反馈」（静默震动 + 简答保留灵动岛）：选择、判断、填空题将关闭在灵动岛显示答案，完全由快捷指令通过震动次数反馈；简答题依旧按原方案在灵动岛显示，长按灵动岛展开阅读，不产生震动。",
                        "震动编码规则：单选题按选项顺序震动（A 震 1 次、B 震 2 次、C 震 3 次、D 震 4 次，以此类推）；多选题按字母升序分组震动，组间自动拉长停顿（至少 1.5 秒）；判断题正确震 1 次、错误震 2 次；无法确定或超出选项范围时不震动。",
                        "首页可调节「震动间隔」并点击「试震 3 次」测试手感（快捷指令触发系统震动，单次震动时长由 iOS 控制，间隔以此处设置为准）；简答题展开字号可在首页 9～22 pt 间调整。"
                    ])
                    guideSection("5. App 内手动使用与清理", icon: "doc.text.magnifyingglass", steps: [
                        "在首页「导入文字」中可直接粘贴题目或点「使用内置样题」，查看筛选结果后点击「直接发送并获取精简答案」。",
                        "若使用「导入复习文本」动作把文字传入 App，打开后会自动筛选并直接发送，无需再次确认。",
                        "点击首页「关闭自学反馈」可清空当前灵动岛内容并保留常驻状态；关闭「常驻灵动岛」开关则彻底结束实时活动。"
                    ])
                    guideSection("6. 常见问题排查", icon: "questionmark.circle", steps: [
                        "提示未开启 AI 或快捷指令未授权：先在「AI 设置」中开启并保存，再打开首页「允许快捷指令主动提交自学文本」。",
                        "简答题提示未开启常驻灵动岛：在 iPhone 系统设置中允许拾题使用「实时活动」，然后重新打开首页「常驻灵动岛」。",
                        "快捷指令报「等待失败，无法将文本转换为数字」：检查第 4 步是否为「获取字典值」（键填 waits），且第 5 步「重复每一项」的输入必须选第 4 步的「字典值」而非整个「字典」。",
                        "提示选项不完整或包含敏感信息：请让屏幕完整显示一道题的题干与全部选项，避开验证码或个人联系方式弹窗后重试。"
                    ])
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
