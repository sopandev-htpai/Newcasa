import SwiftUI

struct SidebarView: View {
    @ObservedObject var library: LibraryViewModel

    var body: some View {
        List(selection: Binding(
            get: { library.selectedFolder },
            set: { library.selectFolder($0) }
        )) {
            ForEach(library.rootFolders) { node in
                FolderRowView(node: node, library: library)
            }
        }
        .listStyle(.sidebar)
        .frame(minWidth: 200)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Button(action: { library.addFolder() }) {
                    Label("Add Folder", systemImage: "plus")
                        .font(.callout)
                }
                .buttonStyle(.plain)
                .padding(10)
                Spacer()
            }
            .frame(maxWidth: .infinity)
            .background(.bar)
            .overlay(Divider(), alignment: .top)
        }
        .navigationTitle("")
        .toolbar {
            ToolbarItem(placement: .navigation) {
                HStack(spacing: 8) {
                    Image("Logo")
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 20, height: 20)
                    Text("Newcasa")
                        .font(.headline)
                }
                .padding(.horizontal, 6)
                .accessibilityLabel("Newcasa")
            }
        }
    }
}

// MARK: - Folder row

struct FolderRowView: View {
    @ObservedObject var node: FolderNode
    @ObservedObject var library: LibraryViewModel

    var body: some View {
        DisclosureGroup(isExpanded: $node.isExpanded) {
            ForEach(node.children) { child in
                Label(child.name, systemImage: "folder")
                    .tag(child)
                    .contextMenu {
                        Button("Remove", role: .destructive) {
                            library.removeFolder(child)
                        }
                    }
            }
        } label: {
            Label {
                HStack {
                    Text(node.name)
                    Spacer()
                    if node.photoCount > 0 {
                        Text("\(node.photoCount)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            } icon: {
                Image(systemName: "folder.fill")
                    .foregroundStyle(Color.accentColor)
            }
        }
        .tag(node)
        .contextMenu {
            Button("Reveal in Finder") {
                FileService.revealInFinder(url: node.url)
            }
            Divider()
            Button("Remove Folder", role: .destructive) {
                library.removeFolder(node)
            }
        }
    }
}
