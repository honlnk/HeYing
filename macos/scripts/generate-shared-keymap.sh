#!/bin/bash
# 从 macOS 核心层 Flypy.swift 生成跨端共享键位数据 shared/flypy-keymap.json。
#
# 用法：
#   macos/scripts/generate-shared-keymap.sh
#
# 数据约定见 docs/开发计划-Android版与仓库多平台迁移.md §3.3。
# macOS 侧由 SharedKeymapParityTests 校验 JSON 与 Swift 常量一致，Android 侧直接打包该文件。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
FLYPY="$ROOT/macos/Sources/HeYingCore/Flypy.swift"
LAYOUT="$ROOT/macos/Sources/HeYingCore/KeyboardLayout.swift"
OUTPUT="$ROOT/shared/flypy-keymap.json"

if [[ ! -f "$FLYPY" ]]; then
    echo "找不到 $FLYPY" >&2
    exit 1
fi

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/heying-keymap.XXXXXX")"
cleanup() { rm -rf "$WORK_DIR" 2>/dev/null || true; }
trap cleanup EXIT

cat > "$WORK_DIR/main.swift" <<'SWIFT'
import Foundation

let rows = LettersKeyboardLayout.rows.map { row in
    row.keys.map(\.id).joined()
}

let keys: [[String: Any]] = Flypy.keyMetadata.map { metadata in
    let initialLine: String?
    if let label = metadata.initialLabel {
        initialLine = label
    } else if metadata.isZeroInitialStarter {
        initialLine = String(metadata.letter)
    } else {
        initialLine = nil
    }
    return [
        "letter": String(metadata.letter),
        "initialLabel": metadata.initialLabel.map { $0 as Any } ?? NSNull(),
        "initialLine": initialLine.map { $0 as Any } ?? NSNull(),
        "finalLabels": metadata.finalLabels,
        "isZeroInitialStarter": metadata.isZeroInitialStarter
    ]
}

let payload: [String: Any] = [
    "version": 1,
    "syllables": Flypy.syllableList,
    "rows": rows,
    "rowInsets": LettersKeyboardLayout.rowInsets,
    "keys": keys
]

let output = CommandLine.arguments[1]
var data = try JSONSerialization.data(
    withJSONObject: payload,
    options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
)
data.append(0x0A)
try data.write(to: URL(fileURLWithPath: output))
print("已生成 \(output)（\(keys.count) 键，\(Flypy.syllableList.count) 音节）")
SWIFT

swiftc -O "$FLYPY" "$LAYOUT" "$WORK_DIR/main.swift" -o "$WORK_DIR/generate-keymap"
mkdir -p "$(dirname "$OUTPUT")"
"$WORK_DIR/generate-keymap" "$OUTPUT"
