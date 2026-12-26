import SwiftUI

struct ModuleSidebarFilterBar: View {
    @Binding var selection: ModuleFilter
    @Binding var sortOrder: ModuleSortOrder
    @Binding var searchText: String
    @Environment(AppModel.self) private var model
    @Binding var conditions: SavedModuleFilter
    @State private var showsLibrary = false
    let counts: [ModuleFilter: Int]
    let resultCount: Int

    private var hasSearchQuery: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Text("模块库")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("\(resultCount)")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel("当前显示 \(resultCount) 个模块")
                Spacer(minLength: 0)
                filterMenu
                sortMenu
                Button { showsLibrary = true } label: { Image(systemName: "tag") }
                    .buttonStyle(.borderless).help("组合筛选、常用筛选和标签管理")
                    .accessibilityLabel("筛选和标签管理")
                    .popover(isPresented: $showsLibrary) {
                        ModuleLibraryPanel(conditions: $conditions, preset: $selection, query: $searchText).environment(model)
                    }
            }

            HStack(spacing: 4) {
                ForEach(ModuleFilter.quickPresets) { filter in
                    chip(filter)
                }
            }

            if selection != .all || hasSearchQuery || !conditions.summary.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: selection == .all ? "magnifyingglass" : selection.systemImage)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Design.Palette.accent)
                    Text([activeFilterSummary, conditions.summary].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    Button("重置") {
                        conditions = SavedModuleFilter()
                        selection = .all
                        searchText = ""
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11, weight: .medium))
                    .help("清除筛选与搜索，显示所有模块")
                    .accessibilityLabel("清除筛选与搜索")
                    .accessibilityIdentifier("modules.reset-filters")
                }
                .padding(.top, 1)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("modules.filters")
    }

    private var activeFilterSummary: String {
        if selection != .all && hasSearchQuery {
            return "\(selection.title) · “\(searchText)”"
        }
        if hasSearchQuery {
            return "搜索：“\(searchText)”"
        }
        return selection.title
    }

    private func chip(_ filter: ModuleFilter) -> some View {
        let count = counts[filter, default: 0]
        let isSelected = selection == filter
        let isUrgent = filter == .attention && count > 0
        let activeColor = isUrgent && isSelected ? Design.Palette.warning : Design.Palette.accent

        let textColor: Color = isSelected ? activeColor : (isUrgent ? Design.Palette.warning : .secondary)
        let countColor: Color = isSelected ? activeColor : (isUrgent ? Design.Palette.warning : Color.secondary.opacity(0.75))

        return Button { selection = filter } label: {
            HStack(spacing: 3) {
                Text(filter == .attention ? "待处理" : filter.title)
                Text("\(count)")
                    .monospacedDigit()
                    .foregroundStyle(countColor)
            }
            .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
            .lineLimit(1)
            .foregroundStyle(textColor)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .background(
                isSelected ? activeColor.opacity(0.12) : Color.clear,
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("筛选：\(filter.title)（\(count) 个模块）")
        .accessibilityLabel("\(filter.title)，\(count) 个模块")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("modules.filter.\(filter.rawValue)")
    }

    private var filterMenu: some View {
        Menu {
            Button { selection = .all } label: {
                Label("全部（\(counts[.all, default: 0])）", systemImage: selection == .all ? "checkmark" : ModuleFilter.all.systemImage)
            }
            ForEach(ModuleFilterGroup.allCases) { group in
                Section(group.title) {
                    ForEach(ModuleFilter.allCases.filter { $0.group == group }) { filter in
                        Button { selection = filter } label: {
                            Label("\(filter.title)（\(counts[filter, default: 0])）",
                                  systemImage: selection == filter ? "checkmark" : filter.systemImage)
                        }
                    }
                }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .font(.system(size: 12))
                .frame(width: 20, height: 20)
                .foregroundStyle(selection == .all ? Color.secondary : Design.Palette.accent)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("筛选：\(selection.title)")
        .accessibilityLabel("筛选模块")
        .accessibilityValue(selection.title)
        .accessibilityIdentifier("modules.filter-menu")
    }

    private var sortMenu: some View {
        Menu {
            ForEach(ModuleSortOrder.allCases) { order in
                Button { sortOrder = order } label: {
                    Label(order.title, systemImage: sortOrder == order ? "checkmark" : order.systemImage)
                }
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
                .font(.system(size: 11))
                .frame(width: 20, height: 20)
                .foregroundStyle(sortOrder == .nameAsc ? Color.secondary : Design.Palette.accent)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("排序：\(sortOrder.title)")
        .accessibilityLabel("模块排序")
        .accessibilityValue(sortOrder.title)
        .accessibilityIdentifier("modules.sort-menu")
    }
}

private struct ModuleLibraryPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var conditions: SavedModuleFilter
    @Binding var preset: ModuleFilter
    @Binding var query: String
    @State private var name = ""
    @State private var original: String?
    @State private var tag = ""
    @State private var error: String?
    @State private var deleting = false

    var body: some View {
        Form {
            Section("组合筛选") {
                Picker("标签", selection: $conditions.category) {
                    Text("不限").tag(nil as String?)
                    ForEach(model.commonCategories, id: \.self) { Text($0).tag(Optional($0)) }
                }
                Picker("输出客户端", selection: $conditions.format) {
                    Text("不限").tag(nil as ModuleOutputFormat?)
                    ForEach(ModuleOutputFormat.allCases) { Text($0.title).tag(Optional($0)) }
                }
                Picker("存放位置", selection: $conditions.storage) {
                    Text("不限").tag(nil as ModuleStorageLocation?)
                    ForEach(ModuleStorageLocation.allCases) { Text($0.title).tag(Optional($0)) }
                }
                Picker("更新状态", selection: $conditions.state) {
                    Text("不限").tag(nil as ModuleUpdateState?)
                    ForEach([ModuleUpdateState.current, .never, .failed, .updating], id: \.self) { Text($0.title).tag(Optional($0)) }
                }
            }
            Section("常用筛选 · 包含当前搜索和快捷筛选") {
                HStack {
                    TextField("筛选名称", text: $name)
                    Button("保存") {
                        var item = conditions
                        item.id = UUID()
                        item.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        item.query = query
                        item.preset = preset
                        model.settings.savedModuleFilters.append(item)
                        model.saveSettings()
                        name = ""
                    }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ForEach(model.settings.savedModuleFilters) { item in
                    HStack {
                        Button(item.name) { conditions = item; preset = item.preset; query = item.query; dismiss() }
                        Spacer()
                        Button("移除") {
                            model.settings.savedModuleFilters.removeAll { $0.id == item.id }
                            model.saveSettings()
                        }
                    }.buttonStyle(.borderless)
                }
            }
            Section("管理标签") {
                Picker("原标签", selection: $original) {
                    Text("新增标签").tag(nil as String?)
                    ForEach(model.commonCategories, id: \.self) { Text($0).tag(Optional($0)) }
                }.onChange(of: original) { _, new in tag = new ?? "" }
                HStack {
                    TextField("标签名", text: $tag)
                    Button(original == nil ? "新增" : "重命名") { change(tag) }
                        .disabled(tag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || tag == original)
                    if original != nil { Button("删除", role: .destructive) { deleting = true } }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
        }.formStyle(.grouped).frame(width: 370, height: 485)
        .alert("删除标签“\(original ?? "")”？", isPresented: $deleting) {
            Button("删除标签", role: .destructive) { change("") }
            Button("取消", role: .cancel) {}
        } message: { Text("保留模块，清除其标签并移除引用此标签的常用筛选。") }
    }

    private func change(_ value: String) {
        let old = original
        Task {
            do {
                try await model.changeCategory(from: old, to: value)
                if old != nil && conditions.category == old {
                    conditions.category = value.isEmpty ? nil : value.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                original = nil
                tag = ""
                error = nil
            } catch { self.error = error.localizedDescription }
        }
    }
}
