import AppKit

// 阶段四之前的最小可执行入口；完整应用在后续阶段接入。
let application = NSApplication.shared
application.setActivationPolicy(.accessory)
application.run()
