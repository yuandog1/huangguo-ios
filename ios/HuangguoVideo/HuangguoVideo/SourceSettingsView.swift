import SwiftUI

struct SourceSettingsView: View {
    @ObservedObject var api: HGAPI
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @State private var newURL = ""
    @State private var testingURL: String?
    @State private var testResults: [String: String] = [:]
    @State private var syncing = false
    @State private var notice = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Text("当前生效")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                        Spacer()
                        Text(api.lines.isEmpty ? "无" : api.lines[min(api.activeLineIndex, api.lines.count - 1)].name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.pink)
                    }
                }

                Section("视频源（点击切换，右滑删除自定义源）") {
                    ForEach(Array(api.lines.enumerated()), id: \.element.id) { idx, line in
                        HStack(spacing: 10) {
                            Button {
                                api.selectLine(idx)
                                notice = "已切换到 \(line.name)"
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: api.activeLineIndex == idx ? "checkmark.circle.fill" : "circle")
                                        .foregroundColor(api.activeLineIndex == idx ? .pink : .secondary)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(line.name)
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundColor(.primary)
                                        Text(line.url)
                                            .font(.system(size: 11))
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                        if let r = testResults[line.url] {
                                            Text(r)
                                                .font(.system(size: 11))
                                                .foregroundColor(r.hasPrefix("可用") ? .green : .red)
                                        }
                                    }
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)

                            Button {
                                Task { await test(line) }
                            } label: {
                                if testingURL == line.url {
                                    ProgressView()
                                } else {
                                    Text("测试")
                                        .font(.system(size: 12, weight: .medium))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 5)
                                        .background(Color.pink.opacity(0.12))
                                        .foregroundColor(.pink)
                                        .clipShape(Capsule())
                                }
                            }
                            .buttonStyle(.plain)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            if api.customLines.contains(where: { $0.url == line.url }) {
                                Button(role: .destructive) {
                                    api.removeLine(at: idx)
                                    notice = "已移除 \(line.name)"
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                } footer: {
                    Text("自定义源需指向站点根地址，App 会自动请求 /api/feed/recommend 与 /api/videos/:id/episodes/:ep/playback。")
                }

                Section("添加自定义视频源") {
                    TextField("名称（可选）", text: $newName)
                    TextField("https://example.com 或 example.com", text: $newURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    HStack(spacing: 10) {
                        Button("添加并启用") {
                            let ok = api.addLine(name: newName, url: newURL)
                            if ok {
                                newName = ""
                                newURL = ""
                                notice = "已添加并启用自定义源"
                                dismiss()
                            } else {
                                notice = "地址无效，请检查后重试"
                            }
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(newURL.isEmpty ? Color.gray : Color.pink)
                        .clipShape(Capsule())
                        .disabled(newURL.isEmpty)

                        Button("从发布页同步") {
                            Task { await sync() }
                        }
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.pink)
                        .disabled(syncing)
                        if syncing { ProgressView() }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    Button("恢复内置默认线路") {
                        api.resetLines()
                        testResults = [:]
                        notice = "已恢复内置默认线路"
                    }
                    .foregroundColor(.primary)
                }

                if !notice.isEmpty {
                    Section {
                        Text(notice)
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("视频源设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func test(_ line: HGLine) async {
        testingURL = line.url
        let result = await api.testLine(line)
        await MainActor.run {
            testResults[line.url] = result
            testingURL = nil
        }
    }

    private func sync() async {
        syncing = true
        let count = await api.syncFromHomePage()
        await MainActor.run {
            syncing = false
            notice = count > 0 ? "已从发布页同步 \(count) 条线路" : "同步失败：发布页不可达，请手动添加源地址"
        }
    }
}
