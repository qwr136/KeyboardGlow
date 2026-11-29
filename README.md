# 键盘光效 · KeyboardGlow

为 iOS 16.5 上的苹果自带键盘提供三项外观设置：空格键标签、搜索和完成（确认）键各自的背景色、按下亮起并在松开时淡出的光效。安装包为 RootHide `.deb`，不是第三方输入法，也不是 TrollFools 插件。包名 `com.minis.keyboardglow`，作者 Xiaofei。

## 使用

在 Sileo 导入安装，按提示注销。在系统「设置 → 键盘光效」打开总开关，填写空格标签，并分别设定搜索键和完成键的颜色。清空标签或选择「恢复原样」可恢复该键的原始效果。首轮建议重开测试 App，再分别在备忘录和 Safari 地址/搜索框测试。动作键按系统实际类型区分，普通换行、前往、发送不换色。

默认总开关关闭。只装饰已识别的普通系统键盘，不改变空格、搜索、完成和候选词的原有操作；不读取正在输入的文字，不记录按键，不使用网络。密码框、未识别的输入类型、第三方键盘走原状。当前测试候选对键帽换装采取独立背景和字形层判定；合成绘制或渲染路径不匹配的键帽会保持原样。对长按超过 1.2 秒或多指交叠，不保证持续发光。其他键盘美化插件可能同改一个图层；异常时关闭总开关并重开 App，必要时卸载并注销。

## 静态依据与验证边界

`Filter.Bundles` 指向 UIKit 框架在多个宿主中匹配的过滤条件，并非某个键盘专属进程。运行时限制 iOS 16.5、普通 App 或有明确标识的 InputUI，且只登记键盘类自己的、签名匹配的方法；未确认宿主注入和布局覆盖。布局回调的签名证据来自 [iOS 16.4 头文件转储](https://github.com/lechium/iPhone_OS_16.4_20E247/blob/6e936b9f702d6d5746430d3d918709479dffafb5/System/Library/PrivateFrameworks/UIKitCore/UIKeyboardLayoutStar.h)。单键的独立背景/字形分层、回车类型转发可对照 [同机型 iOS 17.6.1 静态材料](https://github.com/SuperChaoM/iPhone15-3_17.6.1_21G101_Restore/tree/95df6b804bee0e01538eb2ddad0413609938d063/System/Library/PrivateFrameworks/UIKitCore.framework) 中的 `UIKBKeyView`、`UIKBRenderer` 和 `UIKeyboardImpl`。不直接复制这些项目代码，不把静态证据称为 20F66 真机验证。

源码测试：`python3 tests/run_tests.py -v`。macOS GitHub Actions 使用固定来源的 Theos/SDK 编译和验包，构建产物从该次运行的 `packages-roothide` 下载。源码测试、编译验包与真机验证互不替代。

## 真机验收顺序

1. 总开关关时，中文拼音和英文键盘原样；开启后，在备忘录试空格标签、快速输入和长按删除。
2. 给搜索和完成各选一个不同颜色；分别进入带搜索动作和带完成动作的普通输入框，检查空白禁用态和输入后状态。
3. 切到数字符号及第三方键盘、横竖屏与上次测试不同的应用。检查光效在抬指、取消或收起键盘时消失；总开关关闭后恢复原样。
4. 反馈只需 App 名、输入法/布局和使用无隐私测试字符的短录屏，不发送密码或私人聊天内容。
