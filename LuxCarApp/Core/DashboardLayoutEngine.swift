import CoreGraphics
import Foundation

public enum DashboardModule: String, CaseIterable, Codable, Equatable {
    case vietmap
    case youtube
    case googleMaps

    public var displayName: String {
        switch self {
        case .vietmap: return "VietMap HUD"
        case .youtube: return "YouTube"
        case .googleMaps: return "Google Maps"
        }
    }

    public var shortName: String {
        switch self {
        case .vietmap: return "VietMap"
        case .youtube: return "YouTube"
        case .googleMaps: return "G-Maps"
        }
    }

    public var topRatioDescription: String {
        switch self {
        case .vietmap: return "52/48 · Chuẩn Lux A"
        case .youtube: return "16:9 · Chuẩn Video"
        case .googleMaps: return "58/42 · Ưu tiên bản đồ"
        }
    }
}

public enum DashboardSlot: String, Equatable {
    case top
    case bottomLeft
    case bottomRight
}

public struct DashboardArrangement: Codable, Equatable {
    public var top: DashboardModule
    public var bottomLeft: DashboardModule
    public var bottomRight: DashboardModule

    public static let defaultLuxA = DashboardArrangement(
        top: .vietmap,
        bottomLeft: .youtube,
        bottomRight: .googleMaps
    )

    public init(top: DashboardModule, bottomLeft: DashboardModule, bottomRight: DashboardModule) {
        let all: [DashboardModule] = [.vietmap, .youtube, .googleMaps]
        var seen: [DashboardModule] = []
        let candidates = [top, bottomLeft, bottomRight] + all
        for item in candidates where !seen.contains(item) {
            seen.append(item)
            if seen.count == 3 { break }
        }
        self.top = seen[0]
        self.bottomLeft = seen[1]
        self.bottomRight = seen[2]
    }

    public func module(in slot: DashboardSlot) -> DashboardModule {
        switch slot {
        case .top: return top
        case .bottomLeft: return bottomLeft
        case .bottomRight: return bottomRight
        }
    }

    public func slot(for module: DashboardModule) -> DashboardSlot {
        if top == module { return .top }
        if bottomLeft == module { return .bottomLeft }
        return .bottomRight
    }

    public mutating func promoteToTop(_ module: DashboardModule) {
        if top == module { return }
        let oldTop = top
        if bottomLeft == module {
            top = module
            bottomLeft = oldTop
        } else if bottomRight == module {
            top = module
            bottomRight = oldTop
        }
    }

    public mutating func swapBottom() {
        let tmp = bottomLeft
        bottomLeft = bottomRight
        bottomRight = tmp
    }

    public mutating func rotateClockwise() {
        let oldTop = top
        let oldLeft = bottomLeft
        let oldRight = bottomRight
        top = oldLeft
        bottomLeft = oldRight
        bottomRight = oldTop
    }

    public mutating func swap(_ first: DashboardSlot, _ second: DashboardSlot) {
        guard first != second else { return }
        let m1 = module(in: first)
        let m2 = module(in: second)
        set(m2, for: first)
        set(m1, for: second)
    }

    private mutating func set(_ module: DashboardModule, for slot: DashboardSlot) {
        switch slot {
        case .top: top = module
        case .bottomLeft: bottomLeft = module
        case .bottomRight: bottomRight = module
        }
    }
}

public struct DashboardLayoutFrames: Equatable {
    public let topFrame: CGRect
    public let bottomLeftFrame: CGRect
    public let bottomRightFrame: CGRect
    public let topHeightRatio: CGFloat
    public let bottomLeftWidthRatio: CGFloat
    public let isPortrait: Bool
}

public enum DashboardLayoutEngine {
    /// Computes optimal 3-slot frames tailored to the selected top module's aspect ratio.
    /// - Portrait (VinFast Lux A 10.4" vertical CarPlay):
    ///   - YouTube on top: calculates true 16:9 video height (+34pt compact bar), clamped to [0.38, 0.50]
    ///   - Google Maps on top: 58% top / 42% bottom for clear forward navigation
    ///   - VietMap Live on top: 52% top / 48% bottom matching stock Lux A CarPlay Dashboard
    /// - Bottom horizontal split:
    ///   - 50/50 when YouTube and Google Maps share the bottom row
    ///   - 58/42 favoring YouTube or Google Maps when paired with compact VietMap HUD
    public static func computeFrames(
        in bounds: CGRect,
        arrangement: DashboardArrangement,
        spacing: CGFloat = 6.0,
        verticalOffset: CGFloat = 0.0
    ) -> DashboardLayoutFrames {
        let width = max(0, bounds.width)
        let height = max(0, bounds.height)
        let isPortrait = height >= width

        if isPortrait {
            let baseRatio: CGFloat
            switch arrangement.top {
            case .youtube:
                let ideal16x9 = (width * 9.0 / 16.0) + 34.0
                let rawRatio = height > 0 ? (ideal16x9 / height) : 0.45
                baseRatio = min(0.50, max(0.38, rawRatio))
            case .googleMaps:
                baseRatio = 0.58
            case .vietmap:
                baseRatio = 0.52
            }

            let rawTopH = floor(height * baseRatio) + verticalOffset
            let minTopH = floor(height * 0.34)
            let maxTopH = floor(height * 0.66)
            let topH = min(maxTopH, max(minTopH, rawTopH))
            let bottomY = bounds.minY + topH + spacing
            let bottomH = max(0, bounds.maxY - bottomY)

            let leftRatio = bottomLeftRatio(left: arrangement.bottomLeft, right: arrangement.bottomRight)
            let availableBottomW = max(0, width - spacing)
            let leftW = floor(availableBottomW * leftRatio)
            let rightW = max(0, availableBottomW - leftW)

            let topFrame = CGRect(x: bounds.minX, y: bounds.minY, width: width, height: topH)
            let bottomLeftFrame = CGRect(x: bounds.minX, y: bottomY, width: leftW, height: bottomH)
            let bottomRightFrame = CGRect(x: bounds.minX + leftW + spacing, y: bottomY, width: rightW, height: bottomH)

            return DashboardLayoutFrames(
                topFrame: topFrame,
                bottomLeftFrame: bottomLeftFrame,
                bottomRightFrame: bottomRightFrame,
                topHeightRatio: height > 0 ? (topH / height) : baseRatio,
                bottomLeftWidthRatio: leftRatio,
                isPortrait: true
            )
        } else {
            // Landscape fallback: primary on left, two secondary cards stacked on right
            let primaryRatio: CGFloat
            switch arrangement.top {
            case .youtube: primaryRatio = 0.56
            case .googleMaps: primaryRatio = 0.60
            case .vietmap: primaryRatio = 0.55
            }

            let primaryW = floor((width - spacing) * primaryRatio)
            let secondaryX = bounds.minX + primaryW + spacing
            let secondaryW = max(0, bounds.maxX - secondaryX)
            let halfH = floor((height - spacing) * 0.5)
            let lowerY = bounds.minY + halfH + spacing
            let lowerH = max(0, bounds.maxY - lowerY)

            let topFrame = CGRect(x: bounds.minX, y: bounds.minY, width: primaryW, height: height)
            let bottomLeftFrame = CGRect(x: secondaryX, y: bounds.minY, width: secondaryW, height: halfH)
            let bottomRightFrame = CGRect(x: secondaryX, y: lowerY, width: secondaryW, height: lowerH)

            return DashboardLayoutFrames(
                topFrame: topFrame,
                bottomLeftFrame: bottomLeftFrame,
                bottomRightFrame: bottomRightFrame,
                topHeightRatio: primaryRatio,
                bottomLeftWidthRatio: 0.5,
                isPortrait: false
            )
        }
    }

    private static func bottomLeftRatio(left: DashboardModule, right: DashboardModule) -> CGFloat {
        if left == .vietmap && right != .vietmap {
            return 0.42
        }
        if right == .vietmap && left != .vietmap {
            return 0.58
        }
        return 0.50
    }
}
