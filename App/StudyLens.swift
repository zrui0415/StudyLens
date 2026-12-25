import SwiftUI
import ActivityKit

@main
struct StudyLens: App {
    var body: some Scene {
        WindowGroup {
            Dashboard(session: Session.shared)
        }
    }
}

private let lagoon = Color(red: 0.02, green: 0.42, blue: 0.38)
private let ink = Color(red: 0.05, green: 0.16, blue: 0.21)

private struct Panel<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14, content: content)
            .frame(maxWidth: .infinity, alignment: .leading).padding(20)
            .background(.white, in: RoundedRectangle(cornerRadius: 22))
    }
}

struct Dashboard: View {
    @ObservedObject var session: Session
    @State private var sample = false
    @State private var guide = false
    @State private var editingAI = false
    @Environment(\.scenePhase) private var scene

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Label("拾题", systemImage: "text.viewfinder").font(.largeTitle.bold())
                    Spacer()
                    Label(session.ai.enabled ? "AI 答题" : "本机识别", systemImage: session.ai.enabled ? "sparkles" : "iphone")
                        .font(.caption.bold()).foregroundStyle(lagoon)
                }
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Circle().fill(session.isRunning ? Color.mint : Color.gray).frame(width: 9, height: 9)
                        Text(session.isRunning ? "屏幕共享中" : "屏幕共享").font(.subheadline.weight(.medium))
                        Spacer()
                        if !session.message.isEmpty {
                            Text(session.symbol).font(.title.bold().monospacedDigit()).foregroundStyle(.mint)
                        }
                    }
                    Text(session.message.isEmpty ? session.symbol : session.message).font(.title2.bold())
                    if session.testing {
                        action("结束测试", icon: "stop.circle") { Task { await session.endTest() } }
                    } else if session.phase == .idle {
                        action("开启屏幕共享", icon: "rectangle.on.rectangle") { session.choose() }
                    } else if session.isRunning {
                        action("结束共享并清空文字", icon: "stop.circle") {
                            Task { await session.stop() }
                        }
                    } else if session.phase == .choosing {
                        Button("取消", role: .cancel) { Task { await session.stop() } }
                    } else { ProgressView().tint(.white) }
                }
                .padding(22).foregroundStyle(.white)
                .background(LinearGradient(colors: [ink, lagoon], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 26))
                Text("共享期间系统持续采集全屏，约 10 分钟后请求停止。触发时在本机识别一帧，图片不保存、不上传。" + (session.ai.enabled ? "筛选后的文字会发送给 \(session.ai.displayName)，请留意同屏通知。" : "当前不发送文字。"))
                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
                Panel {
                    Button { editingAI = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "sparkles").foregroundStyle(lagoon)
                            VStack(alignment: .leading, spacing: 5) {
                                Text("AI 设置").font(.headline)
                                Text(session.ai.enabled ? "\(session.ai.displayName) · \(session.ai.model)" : "自动答题已关闭")
                                    .font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(session.phase != .idle)
                    if session.phase != .idle {
                        Text("结束共享后可修改接口和密钥。").font(.footnote).foregroundStyle(.secondary)
                    }
                    if !session.lastIssue.isEmpty {
                        Text(session.lastIssue).font(.subheadline).foregroundStyle(.red)
                    }
                }
                Panel {
                    HStack {
                        Label("灵动岛", systemImage: "livephoto").font(.headline)
                        Spacer()
                        Text(session.islandStatus).font(.subheadline.bold()).foregroundStyle(lagoon)
                    }
                    Text("实时活动权限\(session.allowed ? "已开" : "未开")  ·  \(session.extensionPresent ? "已找到扩展文件" : "未找到扩展文件")")
                        .font(.footnote).foregroundStyle(.secondary)
                    if !session.islandNote.isEmpty {
                        Text(session.islandNote).font(.subheadline).textSelection(.enabled)
                    }
                    if !session.allowed {
                        Button("打开拾题设置") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }.tint(lagoon)
                    } else if session.canRetry {
                        Button("重新启动实时活动") { session.retryIsland() }.tint(lagoon)
                    } else if session.phase == .idle && !session.testing {
                        Button("单独测试灵动岛") { session.testIsland() }
                            .buttonStyle(.bordered).tint(lagoon)
                    }
                }
                Panel {
                    Button { sample = true } label: {
                        HStack {
                            Image(systemName: "doc.text").foregroundStyle(lagoon)
                            Text("用内置样题测试").font(.headline)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Divider()
                    DisclosureGroup("如何用操作按钮触发", isExpanded: $guide) {
                        Text("在快捷指令中新建指令，只添加拾题的“识别一次练习文字”。到系统设置的“操作按钮”里选择这条快捷指令。开始共享后，在允许共享的练习页面长按操作按钮。")
                            .font(.subheadline).padding(.top, 8)
                    }.tint(lagoon)
                }
                Panel {
                    Label("本次识别", systemImage: "text.alignleft").font(.headline)
                    if session.recognized.isEmpty {
                        Text("触发后可在这里核对原文。下次识别或结束共享时清空。")
                            .font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        if !session.submitted.isEmpty {
                            DisclosureGroup("发给 AI 的文字") {
                                Text(session.submitted).font(.subheadline).privacySensitive()
                                    .blur(radius: scene == .active ? 0 : 18)
                            }.tint(lagoon)
                            Divider()
                        }
                        Text(session.recognized).font(.body).textSelection(.disabled)
                            .privacySensitive().blur(radius: scene == .active ? 0 : 18)
                    }
                }
            }.padding(20)
        }
        .background(Color(red: 0.94, green: 0.96, blue: 0.95))
        .foregroundStyle(ink).preferredColorScheme(.light)
        .fullScreenCover(isPresented: $sample) { SamplePage(session: session) }
        .sheet(isPresented: $editingAI) {
            AIOptions(settings: session.ai) { session.applySettings($0) }
        }
        .task { await session.prepare() }
        .onChange(of: scene) { _, phase in
            if phase == .active { session.foreground() }
        }
    }

    private func action(_ label: String, icon: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Label(label, systemImage: icon).font(.headline).foregroundStyle(ink)
                .frame(maxWidth: .infinity).padding(14).background(.white, in: Capsule())
        }.buttonStyle(.plain)
    }
}

private struct SamplePage: View {
    @ObservedObject var session: Session
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Text("单选练习    SL4702").font(.headline.monospacedDigit()).foregroundStyle(lagoon)
                    Spacer()
                    Button("返回") { dismiss() }
                }
                Text(Practice.title).font(.title.bold()).padding(.vertical)
                ForEach(Practice.choices.indices, id: \.self) { i in
                    Text(["A", "B", "C", "D"][i] + ".  " + Practice.choices[i])
                        .font(.title3).padding(.leading, 10)
                    Divider()
                }
                if session.isRunning {
                    Button { session.read() } label: {
                        Text(session.phase == .answering ? "答题中…" : session.phase == .reading ? "识别中…" : "识别一次")
                            .font(.headline).frame(maxWidth: .infinity).padding(12)
                    }.buttonStyle(.borderedProminent).disabled(session.phase != .ready)
                    Text(session.message.isEmpty ? session.symbol : session.message).font(.headline)
                    Text(session.ai.enabled ? "由 \(session.ai.displayName) 回答" : "本地样题 · 预设答案")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("结束共享", role: .destructive) { Task { await session.stop() } }
                } else {
                    Text("请先返回首页开启屏幕共享。").foregroundStyle(.secondary)
                }
            }.padding(24)
        }.tint(lagoon).preferredColorScheme(.light)
    }
}
