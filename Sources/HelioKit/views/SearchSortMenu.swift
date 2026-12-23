import SwiftUI

struct SearchSortMenu: View {
  @Binding var sorting: SearchSort
  var title: LocalizedStringKey?
  var inToolbar = false

  private var range: SearchSort.TimeRange {
    sorting.timeRange ?? .all
  }

  var body: some View {
    Menu {
      Picker("Sort", selection: Binding(get: { sorting.order }, set: { sorting = SearchSort($0, range: range) })) {
        ForEach(SearchSort.Order.allCases, id: \.self) { order in
          Text(order.label).tag(order)
        }
      }
      if sorting.timeRange != nil {
        Picker("Time range", selection: Binding(get: { range }, set: { sorting = SearchSort(sorting.order, range: $0) })) {
          ForEach(SearchSort.TimeRange.allCases, id: \.self) { value in
            Label(value.searchLabel, systemImage: value.icon).tag(value)
          }
        }
        .pickerStyle(.menu)
      }
    } label: {
      if inToolbar {
        Label("Sort", systemImage: "arrow.up.arrow.down")
      } else {
        HStack {
          if let title {
            Text(title).foregroundStyle(.primary)
            Spacer()
          }
          Image(systemName: "arrow.up.arrow.down")
          Text(sorting.order.label)
          if sorting.timeRange != nil, title == nil {
            Text(range.searchLabel).foregroundStyle(.secondary)
          }
        }
      }
    }
  }
}
