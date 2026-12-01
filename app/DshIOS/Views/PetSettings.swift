import SwiftUI
import UniformTypeIdentifiers

/// 设置 → 小组件 → 宠物: which one, how big, how loud; import one's own.
struct PetSettingsPage: View {
    @EnvironmentObject private var store: PetStore
    @AppStorage(PetPrefs.enabledKey) private var enabled = true
    @AppStorage(PetPrefs.quietKey) private var quiet = false
    @State private var size = PetSize.current.rawValue
    @State private var importing = false
    @State private var importError: String?
    @State private var confirmingDelete: PetPack?

    var body: some View {
        List {
            Section {
                Picker(selection: $enabled) {
                    Text("显示").tag(true)
                    Text("不显示").tag(false)
                } label: {
                    Label("桌宠", systemImage: "sparkles")
                }
                .pickerValueTint()
            }

            Section {
                ForEach(store.all) { pack in
                    Button { PetPrefs.packID = pack.id } label: { row(pack) }
                        .buttonStyle(.plain)
                        .listRowBackground(pack.id == store.current.id ? Palette.bubble : Color.clear)
                        .contextMenu {
                            if pack.folder?.path.contains(PetPack.importedRoot.path) == true {
                                Button("删除", role: .destructive) { confirmingDelete = pack }
                            }
                        }
                }
            } header: {
                Text("宠物")
            } footer: {
                let chosen = store.all.first { $0.id == PetPrefs.packID }
                let pack = chosen ?? store.all.first
                let author = pack?.author
                let license = pack?.license
                if let author, let license {
                    Text("\(author) · \(license)").font(.caption)
                }
                Text("长按导入的宠物可以删除。")
            }

            Section {
                Button { importing = true } label: {
                    Label("导入", systemImage: "square.and.arrow.down")
                }
                Button { store.float() } label: {
                    Label("让它离开对话框", systemImage: "arrow.up.right")
                }
                Button { PetWindow.shared.dockBack() } label: {
                    Label("回到对话框", systemImage: "arrow.down.and.left")
                }
            } footer: {
                Text("导入你自己的宠物：一个 zip，里面是 pack.json 和序列帧 PNG。")
            }

            Section {
                Picker(selection: $size) {
                    ForEach(PetSize.allCases) { s in Text(s.title).tag(s.rawValue) }
                } label: {
                    Label("大小", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .pickerValueTint()
                .onChange(of: size) { _, v in UserDefaults.standard.set(v, forKey: PetPrefs.sizeKey) }
                if size == PetSize.custom.rawValue {
                    CustomSizeRow()
                }
                Toggle(isOn: $quiet) {
                    Label("安静模式", systemImage: "speaker.slash")
                }
            } footer: {
                Text("安静模式：只做动作，不冒气泡。")
            }
        }
        .navigationTitle("宠物")
        .navigationBarTitleDisplayMode(.inline)
        .followSettings()
        .fileImporter(isPresented: $importing, allowedContentTypes: [.zip, .archive]) { result in
            guard case .success(let url) = result else { return }
            do {
                _ = try PetPack.install(zipAt: url)
                store.imported = (try? PetPack.loadImported()) ?? []
                if let last = store.imported.last { PetPrefs.packID = last.id }
            } catch {
                importError = error.localizedDescription
            }
        }
        .alert("导入失败", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button("好", role: .cancel) {}
        } message: { Text(importError ?? "") }
        .alert("删除这只宠物？", isPresented: Binding(get: { confirmingDelete != nil }, set: { if !$0 { confirmingDelete = nil } })) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                if let p = confirmingDelete {
                    PetPack.remove(p)
                    PetSheet.forget(p)
                    store.imported = (try? PetPack.loadImported()) ?? []
                    if PetPrefs.packID == p.id { PetPrefs.packID = nil }
                }
            }
        } message: { Text("删除后要重新导入才能再用。") }
    }

    private func row(_ pack: PetPack) -> some View {
        HStack(spacing: 12) {
            PetSprite(pack: pack, bodyHeight: 30)
                .frame(width: 44, height: 44, alignment: .bottom)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.bubble))
            Text(verbatim: pack.name)
                .font(.body)
                .foregroundStyle(Palette.ink)
            Spacer()
            if pack.id == store.current.id {
                Image(systemName: "checkmark").foregroundStyle(.tint)
            }
        }
        .contentShape(Rectangle())
    }
}

/// Custom size: body height 15–90 pt as a percentage of standard.
struct CustomSizeRow: View {
    @AppStorage(PetSize.customKey) private var height: Double = 30
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("身体高度 \(Int(height / 30 * 100))%")
                .font(.callout)
            Slider(value: $height, in: 15...90, step: 1.5)
        }
        .padding(.vertical, 2)
    }
}
