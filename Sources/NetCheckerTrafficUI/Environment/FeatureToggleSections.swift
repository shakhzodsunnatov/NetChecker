import SwiftUI
import NetCheckerTrafficCore

/// Фиче-флаги по разделам. Переключатель показывает итоговое значение флага.
struct FeatureToggleSections: View {
    @ObservedObject var store: FeatureToggleStore
    let searchText: String

    var body: some View {
        ForEach(groups, id: \.name) { group in
            Section(group.name) {
                ForEach(group.toggles) { toggle in
                    FeatureToggleRow(
                        toggle: toggle,
                        isOn: store.isEnabled(toggle.key),
                        original: store.originalValue(for: toggle.key),
                        isOverridden: store.override(for: toggle.key) != nil,
                        set: { store.setOverride($0, for: toggle.key) }
                    )
                }
            }
        }
    }

    /// Разделы в том порядке, в котором они описаны в коде
    private var groups: [(name: String, toggles: [FeatureToggle])] {
        let shown = store.toggles.filter { toggle in
            searchText.isEmpty || toggle.title.localizedCaseInsensitiveContains(searchText)
                || toggle.key.localizedCaseInsensitiveContains(searchText)
        }
        return shown.reduce(into: []) { groups, toggle in
            if let index = groups.firstIndex(where: { $0.name == toggle.group }) {
                groups[index].toggles.append(toggle)
            } else {
                groups.append((toggle.group, [toggle]))
            }
        }
    }
}

private struct FeatureToggleRow: View {
    let toggle: FeatureToggle
    let isOn: Bool
    let original: Bool
    let isOverridden: Bool
    let set: (Bool?) -> Void

    var body: some View {
        Toggle(isOn: Binding(
            get: { isOn },
            // Вернули исходное значение — флаг снова следует за сервером
            set: { set($0 == original ? nil : $0) }
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Text(toggle.title)
                if toggle.title != toggle.key {
                    Text(toggle.key).font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                if let details = toggle.details {
                    Text(details).font(.caption).foregroundStyle(.secondary)
                }
                if isOverridden {
                    Text("Changed here, the app has \(original ? "On" : "Off")").font(.caption).foregroundStyle(.orange)
                }
            }
        }
        .swipeActions {
            if isOverridden { Button("Reset") { set(nil) }.tint(.orange) }
        }
    }
}
