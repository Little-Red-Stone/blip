import SwiftUI

// MARK: - 源管理相关模型

struct SourceInfo: Codable, Identifiable {
    let id: String
    let name: String
    let color: String
    let type: String?
    let searchUrl: String?
}

struct WizardTestResult: Codable {
    let ok: Bool
    let count: Int?
    let error: String?
    let sample: [Sample]?
    struct Sample: Codable, Identifiable {
        let name: String
        let version: String?
        var id: String { name + (version ?? "") }
    }
}

// MARK: - 设置页里的更新源区块

struct SourcesSection: View {
    @EnvironmentObject var state: AppState
    @Binding var showAddYaml: Bool
    @Binding var showWizard: Bool
    var onDelete: (String) -> Void

    var body: some View {
        Section("更新源") {
            if state.sites.isEmpty {
                Text("暂无更新源。添加适配器后即可搜索和追踪。")
                    .font(.caption).foregroundColor(.secondary)
            }
            ForEach(state.sites) { s in
                HStack(spacing: 8) {
                    Toggle(isOn: Binding(
                        get: { state.enabledSites.contains(s.id) },
                        set: { on in
                            if on { state.enabledSites.append(s.id) }
                            else { state.enabledSites.removeAll { $0 == s.id } }
                            Task { await saveEnabled() }
                        })) {
                        HStack(spacing: 6) {
                            Circle().fill(Color(hex: s.color)).frame(width: 8, height: 8)
                            Text(s.name).fontWeight(.medium)
                        }
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    Spacer()
                    Text(s.type ?? "html")
                        .font(.caption2).foregroundColor(.secondary)
                    Button {
                        onDelete(s.id)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .help("删除此更新源")
                }
            }
            Button {
                showAddYaml = true
            } label: {
                Label("添加源 (粘贴 YAML)", systemImage: "doc.badge.plus")
            }
            Button {
                showWizard = true
            } label: {
                Label("AI 添加源…", systemImage: "sparkles")
            }
            .help("调用 AI 分析目标站点, 自动生成适配器")
            Text("适配器保存在本地 sources/ 目录, 不会包含在开源仓库中")
                .font(.caption2).foregroundColor(.secondary)
        }
    }

    private func saveEnabled() async {
        let json = (try? JSONEncoder().encode(state.enabledSites))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        _ = try? await API.shared.request("/api/settings", body: ["enabled_sites": json]) as OKResponse
    }
}

// MARK: - 粘贴 YAML 添加

@MainActor
final class AddYamlVM: ObservableObject {
    @Published var yamlText = ""
    @Published var error: String?
}

struct AddYamlSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    var onSaved: () -> Void = {}
    @StateObject private var vm = AddYamlVM()

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("添加更新源 (YAML)").font(.headline)
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundColor(.secondary)
            }
            TextEditor(text: $vm.yamlText)
                .font(.system(size: 12).monospaced())
                .border(Color.secondary.opacity(0.3))
                .frame(minHeight: 260)
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") { Task { await save() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(vm.yamlText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let e = vm.error {
                Text(e).font(.caption).foregroundColor(.red)
            }
        }
        .padding(16)
        .frame(width: 620, height: 420)
    }

    private func save() async {
        do {
            struct R: Codable { let ok: Bool?; let id: String? }
            let r: R = try await API.shared.request("/api/sources/add", body: ["yaml": vm.yamlText])
            state.showToast("已添加源: \(r.id ?? "")")
            onSaved()
            dismiss()
        } catch {
            vm.error = error.localizedDescription
        }
    }
}

// MARK: - AI 添加源向导

@MainActor
final class WizardVM: ObservableObject {
    @Published var url = ""
    @Published var query = "test"
    @Published var phase: WizardPhase = .input
    @Published var yamlText = ""
    @Published var test: WizardTestResult?
    @Published var error: String?
}

enum WizardPhase { case input, generating, preview }

struct SourceWizardSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    var onSaved: () -> Void = {}
    @StateObject private var vm = WizardVM()

    enum Phase { case input, generating, preview }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("AI 添加更新源").font(.headline)
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundColor(.secondary)
            }
            if vm.phase == .input || vm.phase == .generating {
                Form {
                    TextField("站点地址 (首页或搜索页 URL)", text: $vm.url)
                    TextField("验证关键词 (用于测试搜索)", text: $vm.query)
                }
                HStack {
                    Spacer()
                    Button {
                        vm.phase = .generating
                        Task { await generate() }
                    } label: {
                        HStack {
                            if vm.phase == .generating { ProgressView().controlSize(.small) }
                            else { Image(systemName: "sparkles") }
                            Text(vm.phase == .generating ? "opencode 分析中 (可能需要几分钟)…" : "开始生成")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(vm.url.trimmingCharacters(in: .whitespaces).isEmpty || vm.phase == .generating)
                }
                if let e = vm.error {
                    Text(e).font(.caption).foregroundColor(.red)
                }
                Text("将通过本机 opencode CLI 分析站点并生成适配器 YAML, 生成后可预览编辑再保存")
                    .font(.caption2).foregroundColor(.secondary)
            } else {
                if let t = vm.test {
                    HStack(spacing: 10) {
                        Text(t.ok ? "试搜成功: \(t.count ?? 0) 条结果" : "试搜失败")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(t.ok ? Theme.ok : Theme.danger)
                        ForEach(t.sample?.prefix(3) ?? []) { s in
                            Text(s.name).font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                    }
                }
                TextEditor(text: $vm.yamlText)
                    .font(.system(size: 12).monospaced())
                    .border(Color.secondary.opacity(0.3))
                    .frame(minHeight: 220)
                HStack {
                    if let e = vm.error { Text(e).font(.caption).foregroundColor(.red) }
                    Spacer()
                    Button("重新生成") { vm.phase = .input }
                    Button("保存源") { Task { await save() } }
                        .buttonStyle(.borderedProminent)
                        .disabled(vm.yamlText.isEmpty)
                }
            }
        }
        .padding(16)
        .frame(width: 660, height: 480)
    }

    private func generate() async {
        vm.error = nil
        do {
            struct R: Codable {
                let ok: Bool
                let yaml: String?
                let test: WizardTestResult?
                let error: String?
            }
            let r: R = try await API.shared.request("/api/sources/wizard", body: [
                "url": vm.url, "query": vm.query, "xlong": 1,
            ])
            if let e = r.error, !e.isEmpty {
                vm.error = e
                vm.phase = .input
                return
            }
            vm.yamlText = r.yaml ?? ""
            vm.test = r.test
            vm.phase = .preview
        } catch {
            vm.error = error.localizedDescription
            vm.phase = .input
        }
    }

    private func save() async {
        do {
            struct R: Codable { let ok: Bool?; let id: String? }
            let r: R = try await API.shared.request("/api/sources/add", body: ["yaml": vm.yamlText])
            state.showToast("已添加源: \(r.id ?? "")")
            onSaved()
            dismiss()
        } catch {
            state.showToast(error.localizedDescription, isError: true)
        }
    }
}
