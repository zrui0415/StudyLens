# 拾题 · iOS 27 本机验证版

这份源码验证从全屏共享到单帧中文识别、快捷指令和灵动岛状态更新的流程。目标是 iPhone 15 Pro Max 竖屏，最低 iOS 27。源码压缩包不能直接安装。

0.1.1 增加了独立的灵动岛测试。先保持屏幕共享关闭，点「单独测试灵动岛」，上滑回主屏幕查看 OK 或锁屏查看拾题卡片。返回拾题结束测试，再开始共享。首页显示实时活动权限、扩展文件是否存在以及系统启动状态或错误。找到扩展文件不能证明重签后系统已加载扩展，系统已启动也不保证当前屏幕展示该活动。

## 能验证什么

- 只有在你通过系统共享面板开启全屏共享后，App 才会接收画面流。共享持续期间其他 App 和通知也可能出现在画面中。只在有权限共享的内容上使用。
- 点击一次识别或运行对应快捷指令后，App 把下一帧交给本机 Vision 中文及英文识别。其余时间丢弃输入帧。代码不录音、不写入图片或视频、不调用网络服务。
- 上一次的识别文字保存在进程内存中，回到首页可以核对。再次触发或停止共享时清空。共享运行约 10 分钟会请求停止，系统调度可能延迟，请以系统状态为准。
- 灵动岛的 B 只代表应用内预置的 SL4702 样题匹配成功。其他文字只会显示 ✓ 和字符数。没有接入通用 AI。文字与图像都不会送到快捷指令。
- 本版不使用“快速查看”。系统会显示共享状态，其他 App 可能检测到、遮挡或阻止采集。无法保证不出现系统界面、不触发任何事件或学习通允许使用。请勿用于限制共享或外部辅助的场景。

## 在 Windows 准备云端构建

1. 解压源码，确保包含隐藏的 .github/workflows/ios.yml。在自己的私有 GitHub 仓库根目录放入本目录的内容。根目录应直接包含 project.yml、build.sh 和 .github 文件夹。使用 GitHub Desktop 时可将文件复制进本地仓库，提交并推送。不要上传签名文件、私钥、密码或题目。
2. 在默认分支选择 Actions → Build StudyLens → Run workflow。填写与描述文件匹配的主应用 Bundle ID。示例 org.example.StudyLens 仅用于试编译。私有仓库使用 macOS 运行器可能消耗付费额度，运行前请检查账户限额。
3. 工作流使用 GitHub 的 xcode-27 运行器、XcodeGen 和 iOS 27 SDK。先运行样题匹配测试，然后生成工程、编译设备版并核对主程序与扩展。成功后在 Artifacts 下载 StudyLens-unsigned 并解压。若账号暂无此运行器，可在装有 Xcode 27 或更新版本的 macOS 主机上安装 XcodeGen 并在工程根目录执行以下命令。

```sh
LENS_ID=com.example.StudyLens bash build.sh
```

4. 构建结果为 build/StudyLens-unsigned.ipa。此包未签名，不可直接安装。可在本地使用支持嵌套扩展的签名工具，先签扩展再签主应用。工具自动处理嵌套签名时也需要验证扩展未被移除。使用匹配的证书、私钥和描述文件，并确保安装设备符合分发配置。签名过程不需要把证书发给任何人。
5. 例如主程序 ID 为 com.example.StudyLens，扩展 ID 就是 com.example.StudyLens.island。两个目标都需要匹配的签名配置。只有一个限定主应用 ID 的描述文件通常无法签扩展。请提前核对授权范围或单独准备扩展描述文件。不要向任何人发送 .p12 及密码。

## 首次使用与验收

1. 允许拾题显示实时活动。在 App 首页点“开启屏幕共享”，通过系统面板选择整个屏幕。若只允许当前 App，则跨 App 测试无效。
2. 打开内置样题，保持题目和四个选项可见，点“识别一次”。匹配时应显示 B 约 6 秒。若显示 ✓，返回首页检查原文是否缺失编号、题干或选项。此页仅用于验证识别链路。
3. 打开系统快捷指令，新建一个只含“拾题 → 识别一次练习文字”的指令。不要重复添加系统的“获取屏幕内容”。在“设置 → 操作按钮 → 快捷指令”中选择新指令。另一个可用操作是“结束拾题共享”。
4. 跨应用测试可在备忘录中新建一页，只写自己编的普通练习文字，长按操作按钮。观察是否显示 ✓，再回到拾题检查原文。灵动岛由系统管理，可能被共享状态占用或合并。若实时活动不可用，可在首页查看结果。首次权限提示应在测试阶段完成。
5. 验证空白画面、快速连续触发、识别时结束共享、从系统控件停止后重启。正在识别时会忽略重复请求。显示 ? 代表未及时收到有效帧或识别超时，! 表示错误，0 表示未读到文字。静止页面、横屏和受保护内容可能造成识别失败。
6. 用完点“结束共享并清空文字”，核对系统共享状态已消失。若仍在共享，从系统共享控件手动停止。锁屏前也请结束共享。

## 技术资料

- [Apple 的 iOS 27 屏幕采集示例](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-on-ios)
- [Apple Vision 文字识别](https://developer.apple.com/documentation/vision/recognizing-text-in-images)
- [Apple 的实时活动说明](https://developer.apple.com/documentation/activitykit/activity)
- [屏幕共享时的内容保护](https://developer.apple.com/documentation/swiftui/protecting-sensitive-content-when-screen-sharing)
- [GitHub 托管运行器](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)
- [Apple Ad Hoc 描述文件](https://developer.apple.com/help/account/provisioning-profiles/create-an-ad-hoc-provisioning-profile/)
