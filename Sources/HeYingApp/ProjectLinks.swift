import AppKit
import Foundation

enum ProjectLinks {
    static let websiteURL = URL(string: "https://heying.honlnk.com")!

    static func openWebsite() {
        NSWorkspace.shared.open(websiteURL)
    }
}
