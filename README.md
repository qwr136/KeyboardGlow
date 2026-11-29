# 键盘光效 · KeyboardGlow

为 iOS 16.5 上的 Apple 自带键盘提供空格标签自定义、统一回车键颜色和局部按键反馈。点击时仅当前键帽出现随机色柔光，键帽外沿阴影照亮周围键缝；不把光铺到其他键帽或整片键盘背景。另可独立启用五个目标键的静止随机底色。RootHide `.deb`，不是 TrollFools 注入版。包名 `com.minis.keyboardglow`，作者 Xiaofei。

## 使用

在设置面板开启总开关并填写空格标签。之后：
- 「静止五键随机底色」保持默认关闭；想要截图里五个键的待机随机色，再单独开启它。它只控制大小写、123/ABC切换、空格、删除、发送键，其他键不着静止底色。
- 「启用光效」只在当前键帽上显示每次新随机色的局部柔光，键帽圆角阴影延伸到周围键缝；不会照到其他键帽或整片键盘背景，抬手后当前键局部渐隐。与静止五键开关互不影响。
- 回车键颜色项给搜索／发送／完成这同一个实体键选色，可调透明度。

## 行为边界

静止随机底色默认关闭，开启后只作用于上列五个目标键。密码框、未知输入类型和第三方键盘保持系统原样。不改变按键操作，不读取输入文字、不联网。局部光效要求安全取得当前 `UIKBKeyView` 及其独立背景/字形层；若目标键没有可验证的键帽视图或图层，则跳过光效，不退化为整板泛光。RootHide 键盘宿主通过固定映射读取偏好快照。

## 诊断（默认关闭）

诊断模式默认关闭。测试空格自定义文字时，开启诊断，在普通输入框中按住空格约 1 秒再松开，重复 2–3 次。日志仅记录空格更新阶段和图层状态位，不记录标签文字或任何输入内容。阶段包括 `keyplane-before-orig`、`keyplane-after-orig`、`style-after-call`、`next-main-turn`、`touch-down`、`touch-up-before-restore`。状态位：`0x01` 自定义标签对象存在，`0x02` 已挂在该键视图，`0x04` 标签和键视图在窗口中可见，`0x08` 当前原字形仍在键视图图层且有内容，`0x10` 原字形已隐藏。例：`0x1f` 表示上述五项都满足；它仍只表示图层状态，不保证最终像素显示正确。诊断计数按进程最多 96 条，达到上限后需重启相关宿主进程才会重新采样。

读取过滤日志：

```sh
log show --last 10m --style compact --predicate 'subsystem == "com.minis.keyboardglow" AND category == "diagnostic"'
```

只分享这条过滤后的结果，不要发整份系统日志或 sysdiagnose。空格诊断里的状态位说明见上文；若 `keyplane-after-orig` 状态降低而 `next-main-turn` 恢复，代表补画在后续主线程轮次恢复。`touch-effect` 中的 `gap-aura=yes` 表示找到了可用邻键矩形并裁出了键缝层；`gap-aura=no` 表示为防止染到相邻键，只保留当前键帽光。`touch-skip` 的 `keycap-view-unavailable-or-mismatch` 表示没有可靠匹配当前按键的视图，插件因此跳过，而不退化为整板泛光。

## 静态依据与验证边界

`Filter.Bundles` 指向 UIKit 框架在多个宿主中匹配的过滤条件，并非某个键盘专属进程。运行时会针对 iOS 16.5 的 App／AppeX／InputUI 宿主延迟检查键盘类与方法签名，避免宿主启动时 UIKit 私有类尚未装载而跳过 Hook；是否被目标 RootHide 注入器加载仍需真机确认。跨 App 偏好经固定 RootHide 映射目录中的只读快照共享。布局回调的签名证据来自 [iOS 16.4 头文件转储](https://github.com/lechium/iPhone_OS_16.4_20E247/blob/6e936b9f702d6d5746430d3d918709479dffafb5/System/Library/PrivateFrameworks/UIKitCore/UIKeyboardLayoutStar.h)。单键的独立背景/字形分层、回车类型转发可对照 [同机型 iOS 17.6.1 静态材料](https://github.com/SuperChaoM/iPhone15-3_17.6.1_21G101_Restore/tree/95df6b804bee0e01538eb2ddad0413609938d063/System/Library/PrivateFrameworks/UIKitCore.framework) 中的 `UIKBKeyView`、`UIKBRenderer` 和 `UIKeyboardImpl`。不直接复制这些项目代码，不把静态证据称为 20F66 真机验证。

源码测试：`python3 tests/run_tests.py -v`。macOS GitHub Actions 使用固定来源的 Theos/SDK 编译和验包，构建产物从该次运行的 `packages-roothide` 下载。源码测试、编译验包与真机验证互不替代。

## 真机验收顺序

1. 总开关关闭时，中文拼音和英文键盘恢复系统原色；开启后，在备忘录观察每个键上的不同随机底色，试空格标签与按住发光。
2. 回车键颜色设置支持透明度，搜索、发送、完成三种动作应共享此颜色；Go 等其他动作不在当前映射内。
3. 进入 Safari 或另一普通文本框重复相同测试；切到数字符号及第三方键盘、横竖屏再做负例。检查字形可读性、抬指后柔和淡出；总开关关闭后恢复原样。
4. 反馈请给应用名、键盘布局和使用无隐私测试字符的短录屏，不发送密码或私人聊天内容。
