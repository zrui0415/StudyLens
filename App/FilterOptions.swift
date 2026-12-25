import SwiftUI

struct FilterOptions: View {
    @Environment(\.dismiss) private var dismiss
    @State var draft: TextFilter
    let onSave: (TextFilter) -> Void
    private let tint = Color(red: 0.02, green: 0.42, blue: 0.38)

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("仅预览，不发给 AI", isOn: $draft.previewOnly)
                    Toggle("冲突也发送", isOn: $draft.allowsPartial)
                } footer: {
                    Text("选项缺号、乱序或屏蔽词与题目冲突时，仍将筛选后的题目发给 AI。□ 表示缺失或已屏蔽的文字。开启「仅预览」后始终不会发送。")
                }
                Section {
                    TextEditor(text: $draft.blocked)
                        .frame(minHeight: 105)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .privacySensitive()
                        .accessibilityLabel("屏蔽词，每行一条")
                    HStack {
                        Text("每行一条 · 已填 \(draft.terms.count) 条").font(.footnote)
                        Spacer()
                        Button("清空") { draft.blocked = "" }
                            .disabled(draft.blocked.isEmpty).buttonStyle(.borderless)
                    }
                } header: { Text("屏蔽词") } footer: {
                    Text("填入姓名、学号、误识别的名字或固定水印。仅从本机识别结果中删除匹配文字，忽略大小写和空格。避免使用单个字母或常用数字。")
                }
                Section {
                    HStack(spacing: 24) {
                        diagram.frame(width: 78, height: 168)
                        VStack(alignment: .leading, spacing: 10) {
                            Text("绿色区域参与识别").font(.subheadline.bold())
                            Text("按竖屏边缘裁去固定区域，保留题干、选项字母和最后一行。").font(.footnote)
                            Button("恢复默认范围") {
                                draft.top = 6; draft.bottom = 3
                                draft.left = 0; draft.right = 0
                            }.buttonStyle(.borderless).font(.footnote)
                        }
                    }
                    margin("顶部", $draft.top, 50)
                    margin("底部", $draft.bottom, 40)
                    margin("左侧", $draft.left, 35)
                    margin("右侧", $draft.right, 35)
                } header: { Text("识别区域") } footer: {
                    Text("系统仍会共享整个屏幕。文字筛选无法排除所有隐私信息，请先预览。")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("题目筛选").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { onSave(draft); dismiss() }
                        .disabled(draft.terms.count > 80 || draft.terms.contains { $0.count > 100 })
                }
            }
            .safeAreaInset(edge: .bottom) {
                if draft.terms.count > 80 || draft.terms.contains(where: { $0.count > 100 }) {
                    Text("最多 80 条，每条不超过 100 个字。").font(.footnote).foregroundStyle(.red).padding()
                }
            }
        }.tint(tint)
    }

    private func margin(_ name: String, _ value: Binding<Int>, _ maximum: Int) -> some View {
        HStack {
            Text(name).font(.subheadline)
            Slider(value: Binding(get: { Double(value.wrappedValue) },
                                  set: { value.wrappedValue = Int($0.rounded()) }),
                   in: 0...Double(maximum), step: 1).accessibilityLabel(name)
            Text("\(value.wrappedValue)%").monospacedDigit().font(.footnote)
                .frame(width: 38, alignment: .trailing)
        }
    }
    private var diagram: some View {
        GeometryReader { proxy in
            let r = draft.region
            let w = proxy.size.width
            let h = proxy.size.height
            ZStack(alignment: .topLeading) {
                Color.gray.opacity(0.16)
                VStack(alignment: .leading, spacing: 9) {
                    Capsule().frame(width: 22, height: 5).frame(maxWidth: .infinity)
                    ForEach(0..<10, id: \.self) { i in
                        Capsule().frame(width: i % 3 == 1 ? 37 : 57, height: 4)
                    }
                }.foregroundStyle(.gray.opacity(0.4)).padding(8)
                Rectangle().fill(tint.opacity(0.18)).overlay(Rectangle().strokeBorder(tint, lineWidth: 1.5))
                    .frame(width: w*r.width, height: h*r.height)
                    .offset(x: w*r.minX, y: h*(1-r.maxY))
            }.frame(width: w, height: h).clipShape(RoundedRectangle(cornerRadius: 11))
        }
    }
}
