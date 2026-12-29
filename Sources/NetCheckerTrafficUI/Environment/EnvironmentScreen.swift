import SwiftUI
import NetCheckerTrafficCore

/// Серверы и фиче-флаги приложения
struct EnvironmentScreen: View {
    @ObservedObject private var servers = EnvironmentStore.shared
    @ObservedObject private var toggles = FeatureToggleStore.shared
    @State private var editor: ServerEditorScreen.Target?
    @State private var searchText = ""

    var body: some View {
        NavigationStack {
            List {
                if searchText.isEmpty {
                    ForEach(servers.groups) { group in
                        ServerSection(group: group, store: servers) { editor = $0 }
                    }
                }
                FeatureToggleSections(store: toggles, searchText: searchText)
            }
            .overlay {
                if servers.groups.isEmpty, toggles.toggles.isEmpty {
                    EmptyState(
                        "Nothing to Switch", systemImage: "server.rack",
                        message: "Pass environments and featureToggles to NetChecker.start() and they will appear here."
                    )
                }
            }
            .inlineTitle("Environment")
            .modifier(ToggleSearch(text: $searchText, isEnabled: toggles.toggles.count > 8))
            .toolbar {
                CloseInspectorButton()
                if toggles.overrideCount > 0 {
                    ToolbarItem(placement: .inspectorTrailing) {
                        Button("Reset Flags") { toggles.resetOverrides() }
                    }
                }
            }
        }
        .sheet(item: $editor) { ServerEditorScreen(target: $0) }
    }
}

/// Поиск нужен, только когда флаги не помещаются на экран
private struct ToggleSearch: ViewModifier {
    @Binding var text: String
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if isEnabled {
            content.pinnedSearch(text: $text, prompt: "Feature flag")
        } else {
            content
        }
    }
}

/// Серверы одной группы с отметкой на выбранном
private struct ServerSection: View {
    let group: EnvironmentGroup
    let store: EnvironmentStore
    let edit: (ServerEditorScreen.Target) -> Void

    var body: some View {
        Section {
            let selected = store.selectedEnvironment(in: group.name)?.name
            ServerRow(
                title: "Built-in", detail: "The server this build uses by itself", tint: .gray, isSelected: selected == nil
            ) {
                store.select(nil, in: group.name)
            }
            ForEach(group.environments) { environment in
                ServerRow(
                    title: environment.name, detail: environment.baseURL.absoluteString, tint: environment.kind.tint,
                    isSelected: selected == environment.name
                ) {
                    store.select(environment.name, in: group.name)
                }
                .swipeActions {
                    if store.isCustom(environment.name, in: group.name) {
                        Button("Delete", role: .destructive) { store.removeCustom(environment.name, in: group.name) }
                        Button("Edit") { edit(.init(group: group.name, environment: environment)) }
                    }
                }
            }
            Button("Add Server…") { edit(.init(group: group.name, environment: nil)) }
        } header: {
            Text(group.name)
        } footer: {
            Text("New requests go to the selected server. Sign in again after switching: tokens from one server usually don’t work on another.")
        }
    }
}

private struct ServerRow: View {
    let title: String
    let detail: String
    let tint: Color
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(spacing: 12) {
                Circle().fill(tint).frame(width: 10, height: 10).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.accentColor)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
