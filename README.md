# 键盘光效 · KeyboardGlow

为 iOS 16.5 Apple 自带键盘提供空格标签自定义、统一回车键颜色，以及按下时当前键帽改为柔和随机底色、松手后 1.8 秒内渐隐。静止五键随机底色可另行启用。RootHide `.deb`，作者 Xiaofei，包名 `com.minis.keyboardglow`。

## 使用

在设置面板开启总开关并填写空格标签。之后：
- 「静止五键随机底色」保持默认关闭；想要截图里五个键的待机随机色，再单独开启它。它只控制大小写、123/ABC切换、空格、删除、发送键，其他键不着静止底色。
- 「启用光效」在按下时只为当前键帽叠加一层随机柔和底色；放开后约 1.8 秒内淡回原样。着色层使用原键帽图像作遮罩，并插在背景图和字形之间，不生成跨键波纹、不覆盖其他按键或字母。
- 回车键颜色项给搜索／发送／完成这同一个实体键选色，可调透明度。

## 行为边界

静止随机底色默认关闭，开启后只作用于五个目标键。密码框、未知输入类型和第三方键盘保持系统原样。不改变按键操作，不读取输入文字、不联网。RootHide 键盘宿主通过固定映射读取偏好快照。

## 诊断（默认关闭）

诊断模式默认关闭。文件由 `jbroot("/Library/KeyboardGlow/diagnostics.log")` 解析；`/var/jb/Library/KeyboardGlow/diagnostics.log` 仅是常见映射示例，不保证每台 RootHide 设备一致。打开「设置 → 键盘光效 → 诊断模式」，在出问题的 App 中按几次空格/任意键后，返回设置页点「分享诊断日志」，通过 iOS 分享面板把附件发到本聊天。日志超过 512 KiB 后在下次写入时清空，空格阶段和渲染跟踪各限 1024 条，重新开启会重置预算。记录包含时间、宿主 Bundle ID、触摸及视图编号、功能键类别、图层状态和拒绝原因，不含自定义文字、普通字符键的具体键值、输入内容或触点坐标。若分享按钮提示无日志，先确认诊断开关已打开，再切到问题 App 复现后返回设置分享。

空格状态位：`0x01` 自定义标签存在，`0x02` 挂在键视图，`0x04` 标签/键视图在窗口可见，`0x08` 当前原字形仍在键图层且有内容，`0x10` 原字形隐藏。它们描述图层状态，不等于最终屏幕像素。按键诊断事件 `pressed-key-background-changed` 仅表示本键颜色层成功插入；`touch-skip` 表示当前键帽图层不可安全取得，因此本次不会上色。

Space键底色诊断会记录按压着色跳过原因；若首帧原生渲染图层尚未生成，会在约 0.04、0.10、0.18 秒三个时点有界重取，不会无限轮询。成功后若手指已松开，立即开始 1.8 秒淡出。记录里如果多次出现 `pressed-key-color-retry-exhausted`，表示图层在有限重试窗口内仍不符合安全条件，避免误染字形或其它键帽。


## 静态依据与验证边界

`Filter.Bundles` 指向 UIKit 框架在多个宿主中匹配的过滤条件，并非某个键盘专属进程。运行时会针对 iOS 16.5 的 App／AppeX／InputUI 宿主延迟检查键盘类与方法签名，避免宿主启动时 UIKit 私有类尚未装载而跳过 Hook；是否被目标 RootHide 注入器加载仍需真机确认。跨 App 偏好经固定 RootHide 映射目录中的只读快照共享。布局回调的签名证据来自 [iOS 16.4 头文件转储](https://github.com/lechium/iPhone_OS_16.4_20E247/blob/6e936b9f702d6d5746430d3d918709479dffafb5/System/Library/PrivateFrameworks/UIKitCore/UIKeyboardLayoutStar.h)。单键的独立背景/字形分层、回车类型转发可对照 [同机型 iOS 17.6.1 静态材料](https://github.com/SuperChaoM/iPhone15-3_17.6.1_21G101_Restore/tree/95df6b804bee0e01538eb2ddad0413609938d063/System/Library/PrivateFrameworks/UIKitCore.framework) 中的 `UIKBKeyView`、`UIKBRenderer` 和 `UIKeyboardImpl`。不直接复制这些项目代码，不把静态证据称为 20F66 真机验证。

源码测试：`python3 tests/run_tests.py -v`。macOS GitHub Actions 使用固定来源的 Theos/SDK 编译和验包，构建产物从该次运行的 `packages-roothide` 下载。源码测试、编译验包与真机验证互不替代。

## 活动键视图归属修复（2.90 后）

系统按住空格、删除或回车时，可把 UIKBKeyView 新建或搬到布局外的窗口活动容器。新实现只接受已验证普通输入布局内部 UIKBKeyplaneView.activeKeyViews 当前登记的同一视图、key 和 keyplane，要求同一非空窗口和唯一归属；64 条登记与 128 节点上限，拒绝签名不符、越界、错误对象、跨窗口及歧义。没有全窗口搜索或全局类枚举。文字覆盖与按压颜色在真实活动键自身的独立背景/字形层上应用，不再仅在下方 layout 叠矩形。原生显示内容不满足纯文本策略时仍拒绝 Native 改写，已校验的独立 glyph 标签覆盖继续工作；不修改输入 key 或输入文本。原生按压重绘后补挂本次颜色，松手后不重新激活；矩形兜底升级到真实键层时定向移除旧兜底。

新 UIKit 回归用真实兄弟视图与新建按压实例，验证登记身份、坐标转换、可见颜色像素、字形未染、文字覆盖及旧票据清理；并覆盖错误窗口/plane/类型/重复 owner/预算/ABI 的负例。这仍不是 iOS 16.5 私有键盘真机验收。

### 3.70 可靠性补丁（3.60 后）

- 空格文字：系统 `updateForKeyplane:key:` 原生更新完成后，在 20、60、120、240、420 ms 最多 5 次重新验证并绑定。只允许同一个 space key、keyplane、布局代次、当前窗口及安全普通输入布局；通过活动键登记重定位到新建键视图，禁用/输入状态变化后立即终止。
- 按下键色：首帧真实 cap 尚未就绪时，复用原有限重试，将采样扩到 5 次（40–500 ms），继续按当前 active key/keyplane/窗口/代次验证，前景矩形回退不取消 cap 重试。
- 松手渐隐：放开后在 40 ms 至 1.40 s 增加 7 个 handoff 窗口，复用固定 1.8 秒 deadline；只有唯一、同 key 的普通尺寸 cap 且背景/字形层 ABI 安全时迁移自有色层，不搬原生视图或做跨键盘蒙层。

以上减少 UIKit 晚到重绘造成的丢色机会，不把模拟器通过写成真机保证。

Enable **诊断模式（不记录输入内容）** once per target host before reproduction. Each native touch receives a correlation ID before the UIKit callback; appearance, active-key ownership, cap/fallback rendering, retry and release records reuse that ID. Release samples are collected at ~30, 120, 300, 600, 1000, 1500 and 1820 ms and record only whether the plugin-owned cap/fallback tint is attached, model/presentation opacity and remaining fixed deadline. No typed text, key value, touch coordinates, object address, or app hierarchy is logged. Space diagnostics are capped at 1024 events per process; render traces at 1024; the shared log rotates at 512 KiB. Disable diagnostics after capture to stop sampling, then use **分享诊断日志**.



1. 总开关关闭时，中文拼音和英文键盘恢复系统原色；开启后，在备忘录观察每个键上的不同随机底色，试空格标签与按住发光。
2. 回车键颜色设置支持透明度，搜索、发送、完成三种动作应共享此颜色；Go 等其他动作不在当前映射内。
3. 进入 Safari 或另一普通文本框重复相同测试；切到数字符号及第三方键盘、横竖屏再做负例。检查字形可读性、抬指后柔和淡出；总开关关闭后恢复原样。
4. 反馈请给应用名、键盘布局和使用无隐私测试字符的短录屏，不发送密码或私人聊天内容。

## 原生显示候选修复与真实 UIKit 门禁

新路径只为明确 `Space-Key` 的显示内容另建纯文字副本，不写原 key、原显示对象或输入值。按键绑定必须保持相同布局、keyplane、窗口和展示代次，每次调用仍复验安全输入；复杂图片/变体内容、原生空字符串、后台线程或 ABI 不符均保持原样。显示改动先生成单次渲染授权：外层 `cacheKeysForRenderFlags:` 的所有字符串缓存键（含 token glyph 键）与内层 `traitsForKey:onKeyplane:` 的独立 traits 副本使用同一标题命名空间；显示工厂返回同次授权的纯文字快照。不修改原 traits/hash 或全局禁缓存。改标题、关闭以及布局换代时撤销授权并请求已有原生键视图重绘；旧 UILabel 只在原生缓存/内容实际接管后退让。

按压优先使用独立帽面图像；没有可用图像时优先采集系统 traits 的 paddedFrame、圆角与圆角集合并转换 keyplaneView 坐标，不再额外内缩 2pt。复杂凹角或几何不合法时继续拒绝。兼容矩形路径不等同已取得真实键帽轮廓。

`sh tests/run_effects_uikit_tests.sh reports/uikit` 在已安装的 macOS/Xcode Simulator 中直接运行生产 Effects/Style，并在带项目前缀的运行时替身上直接编入生产 Native：覆盖双层缓存同命名空间、原对象不变、A→B/关闭重绘、无授权安全回退、标签重绘与还原、四边像素、图层顺序、1.8 秒真实动画、旧完成回调与新按压竞争、对象释放、纯显示副本与错误 ABI 拒绝。它是构建前的强制门禁；报告明确分开编译、启动、实际执行，Linux/iSH 返回未执行且失败。**UIKit 隔离层通过不代表 iOS 16.5 Apple 私有键盘 Hook 派发、后台渲染或真机视觉已验收；2.10 的两项真机问题仍需用新包实际复测。**
