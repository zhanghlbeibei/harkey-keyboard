import UIKit

/// 键盘配色与尺寸，对齐参考图（浅蓝灰底板 + 白色字母键 + 蓝灰功能键）
enum Theme {

    static func dynamic(light: UIColor, dark: UIColor) -> UIColor {
        return UIColor { trait in
            trait.userInterfaceStyle == .dark ? dark : light
        }
    }

    /// 底板
    static let background = dynamic(
        light: UIColor(red: 0.845, green: 0.855, blue: 0.875, alpha: 1.0),
        dark: UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1.0)
    )

    /// 字母 / 数字 / 空格键：纯白
    static let letterKey = dynamic(
        light: UIColor.white,
        dark: UIColor(red: 0.34, green: 0.34, blue: 0.36, alpha: 1.0)
    )

    /// 功能键：蓝灰
    static let functionKey = dynamic(
        light: UIColor(red: 0.765, green: 0.788, blue: 0.827, alpha: 1.0),
        dark: UIColor(red: 0.23, green: 0.23, blue: 0.25, alpha: 1.0)
    )

    static let keyText = dynamic(light: UIColor(red: 0.09, green: 0.09, blue: 0.11, alpha: 1.0),
                                 dark: UIColor.white)

    /// 键帽描边（很淡，靠它压出"卡片"感）
    static let keyBorder = dynamic(light: UIColor(white: 0.0, alpha: 0.075),
                                   dark: UIColor(white: 1.0, alpha: 0.06))

    static let candidateText = dynamic(light: UIColor(red: 0.05, green: 0.05, blue: 0.07, alpha: 1.0),
                                       dark: UIColor.white)

    /// 拼音提示、次要文字
    static let secondaryText = dynamic(light: UIColor(white: 0.34, alpha: 1.0),
                                       dark: UIColor(white: 0.72, alpha: 1.0))

    static let divider = dynamic(light: UIColor(white: 0.5, alpha: 0.35),
                                 dark: UIColor(white: 0.65, alpha: 0.28))

    // MARK: - 尺寸

    static let keyCornerRadius: CGFloat = 6
    static let horizontalGap: CGFloat = 4
    static let verticalGap: CGFloat = 5
    static let sideInset: CGFloat = 3
    static let rowHeight: CGFloat = 45
    static let candidateBarHeight: CGFloat = 56
    static let bottomBarHeight: CGFloat = 34
}
