import Foundation
import Testing
@testable import HeYingCore

@Suite("IPC 事件协议")
struct IPCEventTests {
    @Test("单行事件编码与解码往返")
    func roundTrip() throws {
        let event = RimeWireEvent(
            kind: .update,
            timestamp: 1_700_000_000,
            code: "heyk",
            asciiMode: false,
            text: "",
            selectedText: "鹤",
            consumedCodeLength: 2
        )
        let line = RimeEventCodec.encode(event)
        #expect(line.contains("\t"))
        let decoded = try #require(RimeEventCodec.decode(line: line))
        #expect(decoded.kind == .update)
        #expect(decoded.code == "heyk")
        #expect(decoded.selectedText == "鹤")
        #expect(decoded.consumedCodeLength == 2)
        #expect(decoded.asciiMode == false)
    }

    @Test("中文与空字段往返")
    func unicodeAndEmptyFields() throws {
        let commit = RimeWireEvent(
            kind: .commit,
            timestamp: 42,
            code: "",
            asciiMode: true,
            text: "鹤影，",
            selectedText: "",
            consumedCodeLength: 0
        )
        let decoded = try #require(RimeEventCodec.decode(line: RimeEventCodec.encode(commit)))
        #expect(decoded.text == "鹤影，")
        #expect(decoded.code == "")
        #expect(decoded.asciiMode)
    }

    @Test("多行解码忽略坏行")
    func multiLine() {
        let good1 = RimeEventCodec.encode(RimeWireEvent(kind: .hello, timestamp: 1))
        let good2 = RimeEventCodec.encode(RimeWireEvent(kind: .commit, timestamp: 2, text: "鹤影"))
        let contents = good1 + "bad-line\n" + good2 + "\n"
        let events = RimeEventCodec.decode(contents: contents)
        #expect(events.map(\.kind) == [.hello, .commit])
        #expect(events[1].text == "鹤影")
    }

    @Test("非法十六进制与缺字段返回 nil")
    func malformed() {
        #expect(RimeEventCodec.decode(line: "u\t1\tzz\t0\t\t\t0") == nil)
        #expect(RimeEventCodec.decode(line: "u\t1\the\t0") == nil)
        #expect(RimeEventCodec.decode(line: "x\t1\t\t0\t\t\t0") == nil)
    }

    @Test("大小写十六进制均可解码")
    func hexCase() throws {
        let line = "u\t1\t68\t0\t\t\t0"
        #expect(RimeEventCodec.decode(line: line)?.code == "h")
        let upper = "u\t1\t68\t0\t\t\t0"
        #expect(RimeEventCodec.decode(line: upper)?.code == "h")
    }
}
