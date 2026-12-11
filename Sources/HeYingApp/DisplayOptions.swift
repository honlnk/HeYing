import AppKit

struct DisplayOption: Identifiable, Equatable {
    let id: UInt32
    let name: String
    let isPrimary: Bool

    var subtitle: String {
        isPrimary ? "主显示器" : "副显示器"
    }
}

enum DisplayCatalog {
    static func current() -> [DisplayOption] {
        NSScreen.screens.enumerated().compactMap { index, screen in
            guard let id = displayID(for: screen) else { return nil }
            return DisplayOption(
                id: id,
                name: screen.localizedName,
                isPrimary: index == 0
            )
        }
    }

    static func preferred() -> DisplayOption? {
        let options = current()
        if options.count > 1 {
            return options[1]
        }
        return options.first
    }

    static func option(for id: UInt32?) -> DisplayOption? {
        guard let id else { return nil }
        return current().first { $0.id == id }
    }

    static func displayID(for screen: NSScreen) -> UInt32? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return (screen.deviceDescription[key] as? NSNumber)?.uint32Value
    }
}
