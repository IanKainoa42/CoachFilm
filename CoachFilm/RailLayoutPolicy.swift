import CoreGraphics

enum RailLayoutPolicy {
    private static let outerVerticalPadding: CGFloat = 32
    private static let railVerticalPadding: CGFloat = 20
    private static let pinnedTopHeight: CGFloat = Theme.Metrics.tileSize + 8 + (Theme.Metrics.tightGap * 2)
    private static let spacerGap: CGFloat = Theme.Metrics.tightGap
    private static let pinnedBottomHeight: CGFloat = Theme.Metrics.tileSize + (Theme.Metrics.tightGap * 2)

    static func toolSlotLimit(containerHeight: CGFloat, reservesBottomItem: Bool) -> Int {
        let railContentHeight = max(0, containerHeight - outerVerticalPadding - railVerticalPadding)
        let bottomReserve = reservesBottomItem ? pinnedBottomHeight : spacerGap
        let available = max(0, railContentHeight - pinnedTopHeight - bottomReserve)
        let tileStep = Theme.Metrics.tileSize + Theme.Metrics.tightGap
        return max(3, Int((available + Theme.Metrics.tightGap) / tileStep))
    }

    static func cappedTools(_ tools: [String], limit: Int?) -> [String] {
        guard let limit else { return tools }
        return Array(tools.prefix(max(0, limit)))
    }

    static func overflowTools(_ tools: [String], limit: Int?) -> [String] {
        guard let limit, tools.count > limit else { return [] }
        return Array(tools.dropFirst(max(0, limit)))
    }

    static func moveIntoLastVisibleSlot(
        _ id: String,
        in order: [String],
        hiddenTools: Set<String>,
        limit: Int?
    ) -> [String] {
        guard let limit, limit > 0 else { return order }

        var nextOrder = order.filter { $0 != id }
        let visible = nextOrder.filter { !hiddenTools.contains($0) }
        let targetVisibleIndex = min(limit - 1, visible.count)

        if targetVisibleIndex >= visible.count {
            nextOrder.append(id)
        } else {
            let anchor = visible[targetVisibleIndex]
            if let insertionIndex = nextOrder.firstIndex(of: anchor) {
                nextOrder.insert(id, at: insertionIndex)
            } else {
                nextOrder.append(id)
            }
        }

        return nextOrder
    }
}
