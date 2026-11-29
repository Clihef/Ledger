
# 简记 iOS 1.1.1

SwiftUI 工程，最低 iOS 17。版本号为 `1.1.1`，构建号为 `3`。账本存于应用本机目录，金额按整数分保存。

## 构建与安装

在安装了支持 iOS 17 SDK 或更新 SDK 的 Mac 上，用 Xcode 打开 `Jianji.xcodeproj`。选择 `Jianji` 应用及模拟器，点击运行。安装到自己的 iPhone 时，在应用目标的 Signing & Capabilities 中选择自己的开发团队，并在需要时替换 Bundle Identifier，再选择 iPhone 运行。

无签名模拟器构建和业务逻辑检查可从仓库根目录执行：

```sh
xcodebuild -project ios/Jianji.xcodeproj -target Jianji -sdk iphonesimulator -configuration Debug CODE_SIGNING_ALLOWED=NO build SYMROOT=/tmp/jianji-ios-build
swiftc ios/Jianji/LedgerData.swift ios/Jianji/LedgerParser.swift ios/Checks/LedgerSmoke.swift -o /tmp/jianji-smoke
/tmp/jianji-smoke
```

## 在 Windows 查看云端验证

向 `ios/simulator-ci` 推送 iOS 工程或工作流变更后，GitHub Actions 的 `iOS simulator` 工作流会在 macOS 上运行账本检查、编译应用，再在可用的 iPhone 模拟器上安装并启动应用。打开该次运行的 **Artifacts**，下载 `jianji-ios-simulator` 查看启动截图。GitHub Actions 提供日志和截图，交互使用模拟器需要远程连接一台有桌面的 Mac。

## 迁移账本

在 Android「我的」导出 JSON 备份，通过文件传到 iPhone。在 iOS「我的」选「从 JSON 恢复」，检查提示后确认覆盖。iOS 导出的 JSON 也使用同一格式，可导回 Android。两端各自保存本机账本，备份覆盖前请先导出现有数据。

统计页点按趋势柱形或分类可查看对应账单。通过底栏点回「统计」继续查看原有周期和筛选。也可以通过趋势图下方的「查看各期账单」进入明细。
