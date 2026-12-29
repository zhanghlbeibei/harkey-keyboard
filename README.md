# HarKey 九格输入法（iOS 键盘扩展）

一个仿原生风格的 iOS 第三方键盘：**中文九宫格拼音 + 英文全键盘**，全部本地运行、不联网、不需要「完全访问」、不需要 App Group，所以自签名也能正常用。

交付物是这个**完整可编译的 Xcode 工程**，打包走免费的云端 macOS 机器（**GitHub Actions / Codemagic / Azure Pipelines** 三套配置都在仓库里，任选一条），产出**未签名 IPA**，你自己用全能签 / Sideloadly 签名安装。

---

## 一、怎么打出 IPA（不用 Mac）

1. 在 GitHub 上新建一个**空仓库**（Private 也可以，Actions 免费额度对私有仓库同样够用）。
2. 把 `HarKey/` 目录里的**所有内容**（包括 `.github` 隐藏目录）上传到仓库根目录。
   - 网页上传：仓库首页 → `Add file` → `Upload files` → 把 `HarKey` 文件夹里的东西全选拖进去（注意 `.github` 要用 GitHub Desktop 或命令行才会带上）。
   - 命令行更省事：
     ```bash
     cd HarKey
     git init
     git add -A
     git commit -m "HarKey keyboard"
     git branch -M main
     git remote add origin https://github.com/<你的用户名>/<仓库名>.git
     git push -u origin main
     ```
3. 推送后自动触发 `Build unsigned IPA` 工作流（也可以去 Actions 页面点 `Run workflow` 手动跑）。
4. 等 3~6 分钟，进这次运行的页面，底部 **Artifacts** 下载 `HarKey-unsigned-ipa`，解压得到 `HarKey-unsigned.ipa`。

> 工作流会检查 `HarKey.app/PlugIns/HarKeyKeyboard.appex` 是否存在，万一 Xcode 没自动嵌入扩展，脚本会兜底补上；扩展没进包时流水线会直接报错，不会给你一个装上去没键盘的包。
>
> 构建号（`CURRENT_PROJECT_VERSION`）用构建时刻的时间戳（如 `202612291530`），不是固定的 `1`。iOS 会缓存键盘扩展，版本号不变时覆盖安装经常还是旧键盘，这个时间戳就是为了每次装到的都是新扩展。

### 另外两条云端打包路线（仓库不用改，代码一个字不动）

三条路的构建逻辑**完全一样**，都调 `scripts/build-ipa.sh`（装 xcodegen → 生成工程 → `xcodebuild` 关签名 → 校验扩展嵌入 → 打 ipa），改一处三处都生效。

**Codemagic**（个人账号每月 250 分钟免费 macOS M2，产物直链下载，国内访问比 GitHub artifact 舒服）

1. 打开 codemagic.io，用 GitHub 账号登录，`Add application` 选这个仓库；
2. 它会自动读到根目录的 `codemagic.yaml`，直接 `Start new build`；
3. 构建完在 Artifacts 里点 `HarKey-unsigned.ipa` 下载。

**Azure Pipelines**（私有项目每月 1800 分钟免费，单次最长 60 分钟）

1. Azure DevOps 建一个组织 → `Pipelines` → `New pipeline` → 选这个仓库；
2. 配置那一步选 `Existing Azure Pipelines YAML file`，路径填 `/azure-pipelines.yml`；
3. `Run` 之后在运行页面的 Artifacts 里下载 `HarKey-unsigned-ipa`。

**本地/租来的 Mac**（最稳，绕开所有 CI 变数）

```bash
bash scripts/build-ipa.sh     # 输出 HarKey-unsigned.ipa
```

> 从 Windows 推仓库时注意换行符：仓库里已有 `.gitattributes` 强制 `.sh/.yml/.swift` 用 LF，否则 `build-ipa.sh` 会报 `$'\r': command not found`。

## 二、自签名安装

用你熟悉的工具都行：**全能签 / ESign / Sideloadly / AltStore**。

1. 导入 `HarKey-unsigned.ipa`；
2. 选你自己的证书（免费 Apple ID 证书也可以，7 天有效期，到期重签）；
3. 安装到手机。

> 免费个人证书的已知限制：7 天过期需重签、最多 3 个 App。这是苹果的规则，不是工程问题。

## 三、启用键盘

1. 设置 → 通用 → 键盘 → 键盘 → **添加新键盘** → 选 `HarKey`；
2. 在任意输入框长按左下角**地球键**，切到 HarKey；
3. **不需要**打开「完全访问」。所有候选、纠错、学习都在本机完成。

---

## 四、它做了什么

| 能力 | 实现 |
| --- | --- |
| 中文九宫格 | 数字串 → 音节切分（lattice 搜索）→ 词级拼音词库匹配 |
| 词库 | Rime `pinyin_simp` 词级拼音词库，预处理成**九宫格数字索引**（`pyidx.txt` 63,370 条）+ **简拼索引**（`abbrev.txt` 47,982 条），415 个音节 |
| 模糊音 | zh/z、ch/c、sh/s、ang/an、eng/en、ing/in 全部互认（词库与查询用同一套归一化），输 `zong` 也能出「中」 |
| 简拼 | 只打首字母出门（`nh`→你好、`wsm`→为什么、`bhys`→不好意思），2~5 个字形的最常用组合 |
| 候选排序 | 词频 × 词长加成 × 路径折扣；猜测中的末音节降权，简拼降权，全拼结果永远优先 |
| 候选分组 | 「选拼音」在一套数字串的多种音节切分间循环（最多 6 组），候选栏右侧 `⌄` 翻页 |
| 英文 | QWERTY 全键盘、shift 三态（小写/单次大写/大写锁定）、自动句首大写 |
| 英文联想 | 9,884 词词频表，前缀补全 3 个 |
| 拼写纠正 | 空格时对当前单词做编辑距离 1（必要时 2）纠正，只纠正"不在词典里的词" |
| 下一词预测 | 记录你自己输入的词对（bigram），存本机 UserDefaults，最多 400 个前词 × 16 个后词 |
| 中文用户词典 | 你上屏过的词按拼音数字键记住（最多 400 键 × 8 词），下次同一个拼音把它排到第一 |
| 按键触感 | 每按一下 light 轻震（`Key/KeyButton.swift` 里的 `KeyHaptics.enabled` 可关） |
| 长按连发 | 删除键按住连续删除（0.45s 后每 0.075s 一次）；九宫格字母键长按直接出数字 |

按键布局（按真机原生键盘截图 1:1 对齐：5 列网格 + 跨行大键）：

- **中文层**（5 列 × 4 行）
  - 第 1 行：`123` ｜ `，。?!` ｜ `ABC` ｜ `DEF` ｜ `删除`
  - 第 2 行：`#@¥` ｜ `GHI` ｜ `JKL` ｜ `MNO` ｜ `分隔`（就是空格）
  - 第 3 行：`ABC`（竖跨两行，中英切换） ｜ `PQRS` ｜ `TUV` ｜ `WXYZ` ｜ `确认`（竖跨两行）
  - 第 4 行：`选拼音` ｜ `选定`（横跨两列）
  - 没有翻页键、没有空格键（`分隔` 承担空格）；底部只有一条 34pt 空白，地球键由 iOS 自己画
- **候选栏两行**：上行是拼音音节，下行是词语候选，首项是白底胶囊，右侧 `⌄` 翻页
- **英文层**：标准 QWERTY 四行，第二行半格缩进，底行 `123 / 中/英 / space / return`（`中/英` 一键回中文，不用绕 `123` 层）；宿主是发送/搜索场景时回车键变实心蓝白字，预测候选之间是 0.5pt 细竖线、无胶囊
- **数字层**：`123` 一行数字 + 一行英文符号，底行回退 `ABC` 或 `中/英`
- **符号层**：两层都是中文常用标点 `，。、；：？！“”《》【】（）—…`，第三行留 `- / $ & *`，底行同上

`选拼音` 会在这套数字串的多种音节切分之间循环（例如 `64426` 可以是 `ni'hao` 也可以是 `ni'gao`…），候选栏右侧 `⌄` 翻候选页；`选定` 上屏当前首选，`确认` 在有拼音时先上屏、没拼音时才换行。

**不卡的几处设计**：候选计算全部在串行后台队列（`workQueue`）+ 序号丢弃过期结果；候选栏是固定复用池，打字时不再创建/销毁视图；`Predictor` 写 UserDefaults 做了防抖（累计 8 次或空闲 2 秒）；文档前文有本地缓存，不再每按一键就跨进程读一次 `documentContextBeforeInput`。

## 五、想自己调（改完重新推一次就出包）

| 想改什么 | 改哪里 |
| --- | --- |
| 配色（浅色/深色、键帽、键盘底色） | `Keyboard/Theme.swift` |
| 按键高度、行距、候选栏高度、左右边距 | `Keyboard/Theme.swift` 底部尺寸常量（`rowHeight / verticalGap / horizontalGap / sideInset / candidateBarHeight`） |
| 键位布局（哪一行放什么键、跨几行几列） | `Keyboard/KeyboardRootView.swift` 里的 `chineseGrid() / lettersGrid() / numbersGrid() / symbolsGrid()` |
| 候选数量 | `KeyboardRootView.swift` 里 `chinese.groups(forDigits: digits, limit: 9, maxGroups: 6)` |
| 空输入时候选栏是否留白 | `refreshBar()` 的 `.chinese` 分支（现在按原生留白） |
| 联想条显示几个 | `english.suggestions(prefix:limit: 3)` / `predictor.nextWords(after:limit: 3)` |
| 词库 | 换 `Keyboard/Resources/pyidx.txt`（`数字键\t词\t词频`）与 `abbrev.txt`（`首字母数字键\t词\t词频`），都按 key 升序；或改 `tools/build_dict.py` 重新生成 |
| 英文词表 | 换 `Keyboard/Resources/en.txt`（`word\tfreq`，按 word 升序） |
| 应用名 / 图标 | `Support/App-Info.plist` 的 `CFBundleDisplayName`；图标是 `App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png` |
| Bundle ID | `project.yml` 里两处 `PRODUCT_BUNDLE_IDENTIFIER`（扩展必须带 App 的前缀） |

重新生成词库（需要 Python 3）：

```bash
python tools/build_dict.py      # 默认读 %TEMP%\py.yaml 与 %TEMP%\en10k.txt
```

## 六、已知限制（先说清楚，免得你以为是 bug）

1. **拼音组合显示在候选栏第一行（灰色小字）**，没有像系统键盘那样在光标处显示带下划线的拼音。这样做是为了避免 marked text 在光标移动、输入框切换时错乱。
2. 九宫格**没有独立的数字键**：`ABC/DEF/...` 九个键就是拼音键（和参考图一致），要打数字请切 `123` 层。
3. 第 1 行第 2 列是 `，。?!` 键，**点一下输入中文逗号**；其余标点在 `#@¥` 与 `123` 层。
4. **底部条是空的**：地球键是 iOS 系统自己画的，自己再画一个就会变成两个地球。要收起键盘请点宿主界面里的收起/返回（或长按地球）。
5. 不做**按键气泡放大**、不做**滑动输入（滑行打字）**、不做表情面板。
6. 中文词库是通用词库，**不含网络热词/人名**；换词库即可补充。
7. 英文词表 9.9k 词，覆盖日常书写但专业词汇偏少；可以换成 20k/50k 词表。
8. 只做了 iPhone 竖屏（`TARGETED_DEVICE_FAMILY: 1`），iPad 走兼容模式。
9. 词库 1.7MB 在扩展启动时用 mmap + 二分查找，不整体解析，内存占用很低；首次装载放在后台队列，不阻塞第一帧。

## 七、目录结构

```
HarKey/
├── project.yml                     # XcodeGen 工程描述（不用手写 pbxproj）
├── .github/workflows/build-ipa.yml # 云端打包路线 1：GitHub Actions
├── codemagic.yaml                  # 云端打包路线 2：Codemagic
├── azure-pipelines.yml             # 云端打包路线 3：Azure Pipelines
├── .gitattributes                  # 强制脚本/配置用 LF（从 Windows 推仓库必带）
├── scripts/build-ipa.sh            # 三条路线共用的构建+打包脚本（本地 Mac 也能直接跑）
├── App/                            # 宿主 App（引导页 + 图标）
├── Keyboard/                       # 键盘扩展
│   ├── KeyboardViewController.swift
│   ├── KeyboardRootView.swift      # 布局 + 按键事件 + 候选栏
│   ├── KeyboardLayouts.swift       # 键位定义
│   ├── KeyButton.swift             # 自绘键帽
│   ├── CandidateBar.swift
│   ├── ChineseEngine.swift         # 九宫格拼音引擎
│   ├── PinyinStore.swift           # mmap 词库检索
│   ├── EnglishEngine.swift         # 前缀联想 + 拼写纠正
│   ├── Predictor.swift             # 本地 bigram 学习
│   └── Resources/                  # pyidx.txt / abbrev.txt / syllables.txt / en.txt
├── Support/                        # 两个 Info.plist
└── tools/build_dict.py             # 词库预处理脚本
```

## 八、本地 Mac 打包（可选）

```bash
brew install xcodegen
cd HarKey
xcodegen generate
open HarKey.xcodeproj        # 用 Xcode 打开，选自己的 Team 直接 Run
# 或者出未签名包：
bash scripts/build-ipa.sh
```

## 九、词库来源

- 中文词库：Rime `pinyin_simp`（源自 Android PinyinIME 开源词典），可自由再分发；本工程只做了格式转换（词级拼音 + 频次 + zh/ch/sh 模糊音别名）。
- 英文词表：`first20hours/google-10000-english`，公开词频表。

## 十、出问题了先看这里

- **装上后设置里看不到键盘**：确认 IPA 内 `.app/PlugIns/HarKeyKeyboard.appex` 存在；自签名工具要能"签名所有嵌套组件"，旧版工具可能漏签扩展。
- **键盘出现但按键是空白/闪退**：把 Xcode 运行日志里 `HarKeyKeyboard` 的崩溃信息发我，多半是词库资源没进包（检查 `.appex` 里有没有 `pyidx.txt` 与 `abbrev.txt`）。
- **Actions 跑红**：先看 `Build (no codesign)` 那一步的日志；如果是 `xcodegen` 报 spec 错，检查 `project.yml` 缩进有没有被编辑器改掉。
