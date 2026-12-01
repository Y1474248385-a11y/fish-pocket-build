import SwiftUI

/// 桌宠设置的样品页：只有界面，宠物本体和导入逻辑等角色卡定了再接。
/// 入口在设置 →「小组件」栏的「宠物」一行。
struct PetSettingsPage: View {
    @AppStorage(PetSettings.enabledKey) private var enabled = true
    @AppStorage(PetSettings.petKey) private var pet = PetSettings.builtIn[0].id
    @AppStorage(PetSettings.sizeKey) private var size = PetSize.standard.rawValue
    @AppStorage(PetSettings.quietKey) private var quiet = false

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
            } footer: {
                Text("样品：现在只定界面，宠物形象之后用角色卡导入。")
            }

            Section {
                ForEach(PetSettings.builtIn) { p in
                    Button {
                        pet = p.id
                    } label: {
                        HStack(spacing: 12) {
                            PetAvatar(emoji: p.emoji, tint: p.tint, size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name)
                                    .font(.body)
                                    .foregroundStyle(Palette.ink)
                                Text(p.note)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if pet == p.id {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Palette.accent)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(pet == p.id ? Palette.bubble : Color.clear)
                }
            } header: {
                Text("宠物")
            }

            Section {
                NavigationLink { PetImportPage() } label: {
                    Label("导入", systemImage: "square.and.arrow.down")
                }
                NavigationLink { PetImportPage() } label: {
                    Label("让 AI 做一只宠物", systemImage: "wand.and.stars")
                }
                NavigationLink { PetImportPage() } label: {
                    Label("创意工坊", systemImage: "shippingbox")
                }
            } footer: {
                Text("导入你自己的像素宠物：一个 zip，里面是 pack.json 和序列帧 PNG。长按导入的宠物可以删除。")
            }

            Section {
                Picker(selection: $size) {
                    ForEach(PetSize.allCases) { s in
                        Text(s.title).tag(s.rawValue)
                    }
                } label: {
                    Label("大小", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .pickerValueTint()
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
    }
}

/// 占位的导入页：角色卡格式定了再写。
struct PetImportPage: View {
    var body: some View {
        List {
            Section {
                Label("角色卡导入", systemImage: "person.crop.rectangle")
                Text("样品：等你发角色卡，这里再接真实的导入。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("导入宠物")
        .navigationBarTitleDisplayMode(.inline)
        .followSettings()
    }
}

struct BuiltInPet: Identifiable {
    let id: String
    let name: String
    let emoji: String
    let note: String
    let tint: Color
}

enum PetSize: String, CaseIterable, Identifiable {
    case small, standard, large, custom
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .small: "小"
        case .standard: "标准"
        case .large: "大"
        case .custom: "自定义"
        }
    }
}

enum PetSettings {
    static let enabledKey = "pet.enabled"
    static let petKey = "pet.which"
    static let sizeKey = "pet.size"
    static let quietKey = "pet.quiet"

    /// 内置的三个，之后换成角色卡导入的。
    static let builtIn: [BuiltInPet] = [
        BuiltInPet(id: "deepy", name: "Deepy 小鲸鱼", emoji: "🐳", note: "dsh-pet 移植…", tint: .blue),
        BuiltInPet(id: "whaleGirl", name: "鲸娘", emoji: "🐋", note: "dsh-pet 移植…", tint: .cyan),
        BuiltInPet(id: "pinkFish", name: "小粉鱼", emoji: "🐟", note: "dsh-pet 移植…", tint: .pink),
    ]
}

/// 宠物头像：先用 emoji 顶着，角色卡来了再换序列帧。
struct PetAvatar: View {
    let emoji: String
    let tint: Color
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(tint.opacity(0.18))
            Text(emoji)
                .font(.system(size: size * 0.55))
        }
        .frame(width: size, height: size)
    }
}
