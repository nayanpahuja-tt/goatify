import SwiftUI

struct ActionMenu: View {
  @Bindable var launcher: Launcher
  var focus: FocusState<LauncherField?>.Binding

  var body: some View {
    let actions = launcher.filteredActions
    VStack(spacing: 0) {
      ScrollViewReader { proxy in
        ScrollView {
          VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
              if index == 0 || actions[index - 1].group != action.group {
                Text(action.group)
                  .font(.system(size: 11)).foregroundStyle(Theme.faint).lineLimit(1)
                  .padding(EdgeInsets(top: index == 0 ? 6 : 8, leading: 10, bottom: 4, trailing: 10))
              }
              HStack {
                Text(action.title).font(.system(size: 13))
                Spacer()
                if let key = action.key {
                  Text(key.label).font(.system(size: 12)).foregroundStyle(index == launcher.actionSelected ? Theme.secondary : Theme.muted)
                }
              }
              .padding(.horizontal, 10)
              .frame(height: 30)
              .background(RoundedRectangle(cornerRadius: 6).fill(index == launcher.actionSelected ? Color.white.opacity(0.1) : .clear))
              .contentShape(Rectangle())
              .onTapGesture { launcher.runAction(action) }
              .id(action.id)
            }
            if actions.isEmpty {
              Text("No action matches.").font(.system(size: 12.5)).foregroundStyle(Theme.muted).padding(10)
            }
          }
          .padding(6)
        }
        .scrollIndicators(.never)
        .onChange(of: launcher.actionSelected) {
          if actions.indices.contains(launcher.actionSelected) { proxy.scrollTo(actions[launcher.actionSelected].id) }
        }
      }
      .frame(height: listHeight(actions))
      TextField("Search actions…", text: $launcher.actionQuery)
        .textFieldStyle(.plain)
        .font(.system(size: 13))
        .focused(focus, equals: .actions)
        .padding(.horizontal, 14)
        .frame(height: 40)
        .overlay(alignment: .top) { Color.white.opacity(0.08).frame(height: 1) }
    }
    .frame(width: 330)
    .background(Theme.popover)
    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.12)))
    .shadow(color: .black.opacity(0.5), radius: 25, y: 20)
  }

  private func listHeight(_ actions: [Action]) -> CGFloat {
    let groups = actions.indices.filter { $0 == 0 || actions[$0 - 1].group != actions[$0].group }.count
    let rowHeight: CGFloat = 30, headingHeight: CGFloat = 25, padding: CGFloat = 12, emptyHeight: CGFloat = 40
    return min(340, actions.isEmpty ? emptyHeight : CGFloat(actions.count) * rowHeight + CGFloat(groups) * headingHeight + padding)
  }
}
