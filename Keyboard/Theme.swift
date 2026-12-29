import UIKit

/// 配色与尺寸，按真机原生键盘截图换算（390pt 宽）
enum Theme {

    static func dynamic(light: UIColor, dark: UIColor) -> UIColor {
        return UIColor { trait in
            trait.userInterfaceStyle == .dark ? dark : light
        }
    }

    /// 底板
    static let background = dynamic(
        light: UIColor(red: 0.886, green: 0.890, blue: 0.906, alpha: 1.0),
        dark: UIColor(red: 0.110, green: 0.110, blue: 0.118, alpha: 1.0)
    )

    /// 字母 / 数字 / 空格 / 候选键：纯白
    static let letterKey = dynamic(
        light: UIColor.white,
        dark: UIColor(red: 0.396, green: 0.396, blue: 0.420, alpha: 1.0)
    )

    /// 功能键：蓝灰（123 / #@¥ / ABC / 分隔 / 确认 / 删除）
    static let functionKey = dynamic(
        light: UIColor(red: 0.663, green: 0.698, blue: 0.753, alpha: 1.0),
        dark: UIColor(red: 0.290, green: 0.294, blue: 0.318, alpha: 1.0)
    )

    /// 回车键在 .send / .go / .search 时的实心蓝
    static let primaryKey = dynamic(
        light: UIColor(red: 0.0, green: 0.478, blue: 1.0, alpha: 1.0),
        dark: UIColor(red: 0.039, green: 0.518, blue: 1.0, alpha: 1.0)
    )
    static let primaryText = UIColor.white

    static let keyText = dynamic(light: UIColor(red: 0.06, green: 0.06, blue: 0.07, alpha: 1.0),
                                 dark: UIColor.white)

    /// 键帽描边（极淡，只用来压出卡片边缘）
    static let keyBorder = dynamic(light: UIColor(white: 0.0, alpha: 0.04),
                                   dark: UIColor(white: 1.0, alpha: 0.05))

    static let candidateText = dynamic(light: UIColor(red: 0.05, green: 0.05, blue: 0.07, alpha: 1.0),
                                       dark: UIColor.white)

    /// 拼音候选行、次要文字
    static let secondaryText = dynamic(light: UIColor(white: 0.32, alpha: 1.0),
                                       dark: UIColor(white: 0.74, alpha: 1.0))

    /// 首项候选的白底胶囊
    static let pillBackground = dynamic(light: UIColor.white,
                                        dark: UIColor(red: 0.243, green: 0.243, blue: 0.255, alpha: 1.0))

    /// 英文预测条里的细竖线
    static let divider = dynamic(light: UIColor(white: 0.60, alpha: 0.55),
                                 dark: UIColor(white: 0.50, alpha: 0.45))

    /// 候选栏与键区之间的分隔线
    static let barDivider = dynamic(light: UIColor(white: 0.55, alpha: 0.26),
                                    dark: UIColor(white: 0.45, alpha: 0.45))

    // MARK: - 尺寸

    static let keyCornerRadius: CGFloat = 6
    static let horizontalGap: CGFloat = 7
    static let verticalGap: CGFloat = 6
    static let sideInset: CGFloat = 3
    static let rowHeight: CGFloat = 47

    static let pinyinRowHeight: CGFloat = 26
    static let wordRowHeight: CGFloat = 34
    static var candidateBarHeight: CGFloat { pinyinRowHeight + wordRowHeight }

    static let bottomBarHeight: CGFloat = 34

    static let candidateFontSize: CGFloat = 20
    static let pinyinFontSize: CGFloat = 13
}
