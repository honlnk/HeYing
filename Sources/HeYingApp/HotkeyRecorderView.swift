import AppKit
import HeYingCore
import SwiftUI

struct HotkeyRecorderView: View {
    let combo: KeyCombo?
    let onChange: (KeyCombo?) -> Void

    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 8) {
            Button(action: toggleRecording) {
                HStack(spacing: 6) {
                    Image(systemName: isRecording ? "record.circle" : "keyboard")
                        .font(.system(size: 11, weight: .semibold))
                    Text(isRecording ? "请按下组合键…" : (combo?.displayString ?? "未设置"))
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                }
                .frame(minWidth: 128)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            }
            .buttonStyle(.bordered)
            .tint(isRecording ? .accentColor : nil)

            if combo != nil {
                Button("清除") {
                    stopRecording()
                    onChange(nil)
                }
                .buttonStyle(.link)
            }

            if isRecording {
                Button("取消") { stopRecording() }
                    .buttonStyle(.link)
            }
        }
        .onDisappear { stopRecording() }
    }

    private func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        stopRecording()
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                stopRecording()
                return nil
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let candidate = KeyCombo(
                keyCode: event.keyCode,
                command: flags.contains(.command),
                option: flags.contains(.option),
                control: flags.contains(.control),
                shift: flags.contains(.shift)
            )
            guard candidate.isValidGlobalShortcut else {
                NSSound.beep()
                return nil
            }
            stopRecording()
            onChange(candidate)
            return nil
        }
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        isRecording = false
    }
}
