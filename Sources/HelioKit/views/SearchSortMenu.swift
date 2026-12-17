import SwiftUI

struct SearchSortMenu: View {
  @Binding var sorting: SubListingSortOption
  var title: LocalizedStringKey?

  enum Order: String, CaseIterable {
    case relevance, hot, new, top

    var label: LocalizedStringKey {
      switch self {
      case .relevance: "Relevance"
      case .hot: "Hot"
      case .new: "New"
      case .top: "Top"
      }
    }

    func option(_ range: SubListingSortOption.TopListingSortOption) -> SubListingSortOption {
      switch self {
      case .relevance: range == .all ? .best : .controversial(range)
      case .hot: .hot
      case .new: .new
      case .top: .top(range)
      }
    }
  }

  private var order: Order {
    Order(rawValue: sorting.searchSort) ?? .relevance
  }

  private var range: SubListingSortOption.TopListingSortOption {
    sorting.timeRange ?? .all
  }

  private var showsRange: Bool {
    order == .relevance || order == .top
  }

  var body: some View {
    Menu {
      Picker("Sort", selection: Binding(get: { order }, set: { sorting = $0.option(range) })) {
        ForEach(Order.allCases, id: \.self) { option in
          Text(option.label).tag(option)
        }
      }
      if showsRange {
        Picker("Time range", selection: Binding(get: { range }, set: { sorting = order.option($0) })) {
          ForEach(SubListingSortOption.TopListingSortOption.allCases, id: \.self) { value in
            Label(value.searchLabel, systemImage: value.icon).tag(value)
          }
        }
        .pickerStyle(.menu)
      }
    } label: {
      HStack {
        if let title {
          Text(title).foregroundStyle(.primary)
          Spacer()
        }
        Image(systemName: "arrow.up.arrow.down")
        Text(order.label)
        if showsRange, title == nil {
          Text(range.searchLabel).foregroundStyle(.secondary)
        }
      }
    }
  }
}

private extension SubListingSortOption.TopListingSortOption {
  var searchLabel: LocalizedStringKey {
    switch self {
    case .hour: "Past hour"
    case .day: "Past day"
    case .week: "Past week"
    case .month: "Past month"
    case .year: "Past year"
    case .all: "All time"
    }
  }
}
