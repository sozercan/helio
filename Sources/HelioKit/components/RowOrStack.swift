import SwiftUI

struct RowOrStack: Layout {
  var minGap: CGFloat = 8
  var stackSpacing: CGFloat = 4

  private func fitsInRow(_ subviews: Subviews, trailing: CGSize, width: CGFloat?) -> Bool {
    guard let width else { return true }
    return subviews[0].sizeThatFits(.unspecified).width + minGap + trailing.width <= width
  }

  private func leadingSize(_ subviews: Subviews, trailing: CGSize, width: CGFloat?, inRow: Bool) -> CGSize {
    let leadingWidth = width.map { inRow ? $0 - minGap - trailing.width : $0 }
    return subviews[0].sizeThatFits(ProposedViewSize(width: leadingWidth, height: nil))
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
    let trailing = subviews[1].sizeThatFits(.unspecified)
    let inRow = fitsInRow(subviews, trailing: trailing, width: proposal.width)
    let leading = leadingSize(subviews, trailing: trailing, width: proposal.width, inRow: inRow)
    return if inRow {
      CGSize(width: proposal.width ?? leading.width + minGap + trailing.width, height: max(leading.height, trailing.height))
    } else {
      CGSize(width: proposal.width ?? max(leading.width, trailing.width), height: leading.height + stackSpacing + trailing.height)
    }
  }

  func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
    let trailing = subviews[1].sizeThatFits(.unspecified)
    let inRow = fitsInRow(subviews, trailing: trailing, width: bounds.width)
    let leading = leadingSize(subviews, trailing: trailing, width: bounds.width, inRow: inRow)
    subviews[0].place(at: CGPoint(x: bounds.minX, y: inRow ? bounds.midY : bounds.minY), anchor: inRow ? .leading : .topLeading, proposal: ProposedViewSize(leading))
    subviews[1].place(at: CGPoint(x: bounds.maxX, y: inRow ? bounds.midY : bounds.maxY), anchor: inRow ? .trailing : .bottomTrailing, proposal: ProposedViewSize(trailing))
  }
}
