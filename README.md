# Phone Trackpad

把 iPhone 当作 Mac 的触控板，适合用语音控制软件操作、身边没有鼠标的 Mac mini 用户。

两端通过本地网络直接连接并加密，不经过任何服务器，无第三方依赖。名称暂定。

> **状态（2026-12-17）：早期版本，需要自己用 Xcode 构建，没有可下载的预构建版。** 只在一台 Mac（macOS 27.3）和一台 iPhone（iOS 27.2.1）上运行过。指针跟随已在真机上确认；其余项目见“验证情况”。

## 能做什么

- 移动、点击、右键、拖移、双指滚动
- 操作时在系统指针的位置显示一个圆环，停止 2 秒后消失
- 可选：把 iPhone 当作 Mac 的麦克风和扬声器（麦克风需另装音频驱动，扬声器不需要，见 `AUDIO.md`）

**设计范围：** 只负责指针操作和可选音频；文字输入和快捷键交给语音软件。

**还不能做：** 开机登录前使用、登录后自动启动。首次设置和登录时可能需要外接键盘或鼠标。

**尚未实现：** 供 Claude Code 或 Codex 使用的 Skill、免安装的网页触控板。

## 需要什么

- Mac：macOS 14.2 或更高
- iPhone：iOS 17 或更高
- 两台设备在同一 Wi-Fi

以上是项目设定的最低版本，较旧的系统尚未实测。

## 首次连接

1. Mac：打开 Phone Trackpad，按回车或点 Request access，在“系统设置 › 隐私与安全性 › 辅助功能”中允许它。如询问本地网络，选择允许。
2. iPhone：打开 Phone Trackpad，允许本地网络，选择 Mac，输入 Mac 窗口中的 12 位配对码。之后会自动重连。

辅助功能授权需要你本人完成，语音助手可能无法代点。配对码等同于指针控制权，泄露时在 Mac 端按 ⌘N 更换。

## 手势

| 手势 | 作用 |
|---|---|
| 单指滑动 / 轻点 / 连点两下 | 移动 / 点击 / 双击 |
| 双指滑动 / 轻点 | 滚动（带惯性）/ 右键 |
| 轻点后立刻按住滑动 | 拖移 |

## 自己构建

需要 Xcode（项目格式要求 16 或更高，实际只用 27.3 构建过）和已登录 Xcode 的 Apple 账户。安装到 iPhone 时，要开启开发者模式并连接数据线。脚本使用 macOS 自带的 Ruby，无需另装依赖。

    bash tools/build.sh check                      # 不签名，仅验证编译
    bash tools/build.sh mac TEAM_ID                # 生成 Mac 应用，完成后显示所在位置
    bash tools/build.sh iphone TEAM_ID DEVICE_ID   # 签名并安装到 iPhone（会按需注册设备、更新描述文件）

- 免费 Apple 账户签名的 iPhone 应用 7 天后过期，重新运行最后一条命令即可。更新时也用这条命令，会中断正在进行的连接和音频。
- 不用 Apple 账户签名，或不装完整 Xcode 只用命令行工具，是否可行尚未验证。
- 如果提示 Bundle ID 不可用，把 `PhoneTrackpad.xcodeproj/project.pbxproj` 中的 `io.github.lauyihong.phonetrackpad` 换成你自己的。
- 让 Claude Code 或 Codex 代为操作的完整流程尚未验证；登录 Apple 账户、输入密码和系统授权需你本人完成。

## 验证情况

自动测试只覆盖音频、驱动和部分消息格式，不覆盖触控手势、界面、配对和加密连接。真机验证：

- [x] 圆环跟随指针
- [ ] 指针不越出屏幕边缘
- [ ] 移除 Left/Right 按钮后的手机界面（含横屏和屏幕底部误触）
- [ ] 点击、双击打开文件夹、右键菜单
- [ ] Safari 中上下滚动方向与手指一致
- [ ] 拖动窗口；拖动途中锁屏 iPhone，Mac 不会卡在按下状态
- [ ] 输错配对码会被拒绝

音频的验证清单在 `AUDIO.md`，待办事项在 `TODO.md`。

## 更多文档

- 双向音频：`AUDIO.md`
- 设计语汇：`DESIGN.md`；tokens：`design/tokens/tokens.json`；来源与假设：`design/SOURCES.md`
- 修改 tokens 后运行 `ruby tools/tokens.rb`，会校验并重新生成 `Shared/DesignTokens.swift`
