# 键盘光效 · KeyboardGlow

为 iOS 16.5 上的苹果自带键盘提供空格标签自定义、统一的搜索／发送／完成回车键颜色（支持透明度），以及**仅大写切换、123/ABC、空格、删除、回车/发送这五个底部键**的随机静止底色。点任意键时再独立抽取随机光效色，从触点向整片键盘扩散；松手后柔和淡出。RootHide `.deb`，不是第三方输入法或 TrollFools 注入。包名 `com.minis.keyboardglow`，作者 Xiaofei。

## 使用

在 Sileo 导入安装，按提示注销。打开系统「设置 → 键盘光效」并启用总开关，填写空格标签；唯一的回车键颜色项覆盖系统按搜索、发送或完成显示的同一物理按键，并支持透明度。旧 6 位颜色按不透明读取；已有 search/done 分项值时，面板默认以旧 search 颜色作为统一值，第一次保存后合并。键帽随机底色与「启用光效」按压开关分开：关闭光效仍保留彩色底键，关闭总开关则恢复系统键帽。首轮建议依次在设置、备忘录和 Safari 输入框对照。

默认总开关关闭。静止随机底色只应用于上述五个专用键帽，其余字母键、候选栏和工具栏保持原样；按下任何普通键时才出现一次独立随机色的整片键盘扩散波纹，抬指后淡出。不改变按键操作，不读取正在输入的文字、不记录键值、不联网。密码框、未知输入类型和第三方键盘回退为原样。RootHide 沙盒键盘宿主通过固定 `jbroot()` 映射的 `/Library/KeyboardGlow/shared.plist` 读取只读偏好快照；Theos staging 直接把共享目录权限打入包，无需依赖 Sileo 是否传递特定安装环境变量。首次打开插件设置面板时会用现存主偏好写入共享快照，之后由设置面板单写入完整快照。

## 诊断（默认关闭）

在设备上开启诊断模式，用设置、备忘录、出现问题的 App 分别测试：大写、123/ABC、空格、删除、发送键，以及任意字符键产生的整片键盘扩散波纹。只写入 `com.minis.keyboardglow` 分类的 iOS 统一日志：宿主 Bundle ID、键盘布局/Hook 签名是否安装、安全输入traits是否允许、五类静止色键角色、触摸回调和波纹路径状态。不会记录你输入的文字、按键内容或触点坐标。诊断结束后关闭开关；通过终端过滤导出本插件短时日志：

```sh
log show --last 10m --style compact --predicate 'subsystem == "com.minis.keyboardglow" AND category == "diagnostic"'
```

只分享这条过滤后的结果，不要发整份系统日志或 sysdiagnose。若一个失效 App 在日志里完全没有 `process-start` 记录，表示日志路径无法观察到该宿主；若有 `hook-install` 但没有 `keyboard-layout`/`key-touch`，说明布局或事件 Hook 未命中；有 `touch-effect` 仅证明波纹代码已请求，仍需截图确认视觉效果。

## 静态依据与验证边界

`Filter.Bundles` 指向 UIKit 框架在多个宿主中匹配的过滤条件，并非某个键盘专属进程。运行时会针对 iOS 16.5 的 App／AppeX／InputUI 宿主延迟检查键盘类与方法签名，避免宿主启动时 UIKit 私有类尚未装载而跳过 Hook；是否被目标 RootHide 注入器加载仍需真机确认。跨 App 偏好经固定 RootHide 映射目录中的只读快照共享。布局回调的签名证据来自 [iOS 16.4 头文件转储](https://github.com/lechium/iPhone_OS_16.4_20E247/blob/6e936b9f702d6d5746430d3d918709479dffafb5/System/Library/PrivateFrameworks/UIKitCore/UIKeyboardLayoutStar.h)。单键的独立背景/字形分层、回车类型转发可对照 [同机型 iOS 17.6.1 静态材料](https://github.com/SuperChaoM/iPhone15-3_17.6.1_21G101_Restore/tree/95df6b804bee0e01538eb2ddad0413609938d063/System/Library/PrivateFrameworks/UIKitCore.framework) 中的 `UIKBKeyView`、`UIKBRenderer` 和 `UIKeyboardImpl`。不直接复制这些项目代码，不把静态证据称为 20F66 真机验证。

源码测试：`python3 tests/run_tests.py -v`。macOS GitHub Actions 使用固定来源的 Theos/SDK 编译和验包，构建产物从该次运行的 `packages-roothide` 下载。源码测试、编译验包与真机验证互不替代。

## 真机验收顺序

1. 总开关关闭时，中文拼音和英文键盘恢复系统原色；开启后，在备忘录观察每个键上的不同随机底色，试空格标签与按住发光。
2. 回车键颜色设置支持透明度，搜索、发送、完成三种动作应共享此颜色；Go 等其他动作不在当前映射内。
3. 进入 Safari 或另一普通文本框重复相同测试；切到数字符号及第三方键盘、横竖屏再做负例。检查字形可读性、抬指后柔和淡出；总开关关闭后恢复原样。
4. 反馈请给应用名、键盘布局和使用无隐私测试字符的短录屏，不发送密码或私人聊天内容。
