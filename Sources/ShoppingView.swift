import SwiftUI
import SwiftData

struct ShoppingView: View {
    @Query private var entries: [PlanEntry]

    /// Abgehakte Positionen: nur im Speicher, nicht persistiert.
    @State private var checked: Set<String> = []

    var body: some View {
        NavigationStack {
            Group {
                if items.isEmpty {
                    ContentUnavailableView(
                        "Die Einkaufsliste ist leer",
                        systemImage: "basket",
                        description: Text("Plane zuerst Rezepte unter \u{201e}Plan\u{201c} \u{2013} dann erscheinen hier automatisch alle ben\u{f6}tigten Zutaten.")
                    )
                } else {
                    listView
                }
            }
            .navigationTitle("Einkauf")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        checked.removeAll()
                    } label: {
                        Label("Liste neu", systemImage: "arrow.counterclockwise")
                    }
                    .disabled(items.isEmpty && checked.isEmpty)
                }
            }
        }
    }

    private var listView: some View {
        List {
            ForEach(items) { item in
                Button {
                    toggle(item.key)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: checked.contains(item.key) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(checked.contains(item.key) ? Color.green : Color.secondary)
                        Text(item.display)
                            .strikethrough(checked.contains(item.key), color: .secondary)
                            .foregroundStyle(checked.contains(item.key) ? Color.secondary : Color.primary)
                            .multilineTextAlignment(.leading)
                        Spacer()
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .animation(.default, value: checked)
    }

    private var items: [ShoppingItem] {
        ShoppingAggregator.aggregate(entries: entries)
    }

    private func toggle(_ key: String) {
        if checked.contains(key) {
            checked.remove(key)
        } else {
            checked.insert(key)
        }
    }
}
