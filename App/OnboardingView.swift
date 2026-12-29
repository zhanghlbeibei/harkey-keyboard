import SwiftUI

struct OnboardingView: View {
    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    card {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("HarKey 九格输入法")
                                .font(.title2.bold())
                            Text("中文九宫格 + 英文全键盘，纯本地预测，不联网、不上传任何输入内容。")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                    }

                    card {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("启用步骤").font(.headline)
                            step(1, "打开「设置」→「通用」→「键盘」→「键盘」")
                            step(2, "点「添加新键盘」，选择 HarKey")
                            step(3, "在输入位置长按左下角地球键，切到 HarKey")
                            Text("不需要开启「完全访问」——全部预测都在本机完成。")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                    }

                    card {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("它做了什么").font(.headline)
                            feature("keyboard", "中文九宫格：81k 条词级拼音词库，zh/z、ch/c、sh/s 模糊音")
                            feature("text.append", "候选按词频 + 词长排序，长词优先")
                            feature("checkmark.circle", "英文拼写纠正：空格时对当前单词做编辑距离纠正")
                            feature("sparkles", "下一词预测：学习你自己的用词习惯，存在本机")
                        }
                    }

                    card {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("按键说明").font(.headline)
                            feature("delete.left", "删除键按住可连续删除")
                            feature("shift.fill", "shift 循环：小写 → 单次大写 → 大写锁定")
                            feature("globe", "地球键切换到系统键盘")
                        }
                    }
                }
                .padding(18)
            }
            .background(Color(UIColor.systemGroupedBackground))
            .navigationTitle("HarKey")
        }
        .navigationViewStyle(.stack)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color(UIColor.secondarySystemGroupedBackground))
            .cornerRadius(14)
    }

    private func step(_ index: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(index)")
                .font(.footnote.bold())
                .foregroundColor(.white)
                .frame(width: 20, height: 20)
                .background(Color.accentColor)
                .clipShape(Circle())
            Text(text).font(.subheadline)
        }
    }

    private func feature(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .frame(width: 20)
                .foregroundColor(.accentColor)
            Text(text).font(.subheadline)
        }
    }
}

struct OnboardingView_Previews: PreviewProvider {
    static var previews: some View {
        OnboardingView()
    }
}
