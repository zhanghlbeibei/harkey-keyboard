import UIKit

enum KeyAction: Equatable {
    case digit(String)          // 九宫格字母键，进入拼音组合
    case text(String)
    case backspace
    case shift
    case layer(KeyboardLayer)
    case mode                   // 中 / 英 切换
    case space
    case newline
    case globe
    case pageCandidates         // 候选翻页
    case selectPinyin           // 切换音节切分
    case commit                 // 「选定」：上屏当前首选候选
    case dismiss
}

enum KeyboardLayer: Equatable {
    case chinese
    case letters
    case numbers
    case symbols
}

enum KeyStyle {
    case letter      // 白键
    case function    // 蓝灰键
    case primary     // 实心蓝（回车键在 .send/.go/.search 时）
    case plain       // 透明
}

struct KeySpec {
    let action: KeyAction
    var label: String = ""
    var sublabel: String? = nil
    var symbol: String? = nil
    var style: KeyStyle = .letter
    /// 0 表示按样式取默认字号
    var fontSize: CGFloat = 0
    /// 长按要输入的字符（九宫格字母键长按出数字，跟原生一致）
    var longPressText: String? = nil
}

/// 网格单元：行、列可以是小数，用来做"半格缩进"；行跨度只能是整数
struct KeyCell {
    let spec: KeySpec
    let row: Int
    let col: CGFloat
    var colSpan: CGFloat = 1
    var rowSpan: Int = 1
}

struct KeyGrid {
    let cells: [KeyCell]
    let columns: CGFloat
    let rows: Int
}
