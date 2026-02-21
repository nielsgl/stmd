#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

cat > "$TMP_DIR/WI005OutputSinkSmoke.swift" <<'SWIFT'
import Foundation

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

private final class MockClipboardWriter: ClipboardWriting {
    let shouldWrite: Bool
    private(set) var writes: [String] = []

    init(shouldWrite: Bool) {
        self.shouldWrite = shouldWrite
    }

    func writeString(_ value: String) -> Bool {
        writes.append(value)
        return shouldWrite
    }
}

private struct MockAccessibilityChecker: AccessibilityTrustChecking {
    let trusted: Bool

    func isTrusted() -> Bool {
        trusted
    }
}

private final class MockPaster: KeystrokePasting {
    let shouldSucceed: Bool
    private(set) var attempts = 0

    init(shouldSucceed: Bool) {
        self.shouldSucceed = shouldSucceed
    }

    func pasteCommandV() -> Bool {
        attempts += 1
        return shouldSucceed
    }
}

@main
struct WI005OutputSinkSmoke {
    static func main() async {
        let clipboard1 = MockClipboardWriter(shouldWrite: true)
        let paster1 = MockPaster(shouldSucceed: true)
        let sink1 = SystemOutputSink(
            clipboardWriter: clipboard1,
            accessibilityChecker: MockAccessibilityChecker(trusted: true),
            paster: paster1
        )
        let trusted = await sink1.deliver(markdown: "trusted")
        expect(trusted.clipboardWritten, "trusted path writes clipboard")
        expect(trusted.pasteAttempted, "trusted path attempts paste")
        expect(trusted.pasteSucceeded, "trusted path reports paste success")
        expect(trusted.accessibilityTrusted, "trusted path reports accessibility trusted")
        expect(clipboard1.writes == ["trusted"], "trusted path writes expected markdown")
        expect(paster1.attempts == 1, "trusted path performs one paste attempt")

        let clipboard2 = MockClipboardWriter(shouldWrite: true)
        let paster2 = MockPaster(shouldSucceed: true)
        let sink2 = SystemOutputSink(
            clipboardWriter: clipboard2,
            accessibilityChecker: MockAccessibilityChecker(trusted: false),
            paster: paster2
        )
        let denied = await sink2.deliver(markdown: "denied")
        expect(denied.clipboardWritten, "denied path still writes clipboard")
        expect(!denied.pasteAttempted, "denied path does not attempt paste")
        expect(!denied.accessibilityTrusted, "denied path reports accessibility denied")
        expect(paster2.attempts == 0, "denied path performs zero paste attempts")

        let clipboard3 = MockClipboardWriter(shouldWrite: false)
        let paster3 = MockPaster(shouldSucceed: true)
        let sink3 = SystemOutputSink(
            clipboardWriter: clipboard3,
            accessibilityChecker: MockAccessibilityChecker(trusted: true),
            paster: paster3
        )
        let clipboardFailure = await sink3.deliver(markdown: "clipboard-failure")
        expect(!clipboardFailure.clipboardWritten, "clipboard failure reports failure")
        expect(!clipboardFailure.pasteAttempted, "clipboard failure must not attempt paste")
        expect(paster3.attempts == 0, "clipboard failure performs zero paste attempts")

        let clipboard4 = MockClipboardWriter(shouldWrite: true)
        let paster4 = MockPaster(shouldSucceed: false)
        let sink4 = SystemOutputSink(
            clipboardWriter: clipboard4,
            accessibilityChecker: MockAccessibilityChecker(trusted: true),
            paster: paster4
        )
        let pasteFailure = await sink4.deliver(markdown: "paste-failure")
        expect(pasteFailure.clipboardWritten, "paste failure path keeps clipboard success")
        expect(pasteFailure.pasteAttempted, "paste failure path still attempts paste")
        expect(!pasteFailure.pasteSucceeded, "paste failure path reports paste failure")
        expect(paster4.attempts == 1, "paste failure path performs one paste attempt")

        print("WI-005 output sink smoke: PASS")
    }
}
SWIFT

swiftc \
  "$TMP_DIR/WI005OutputSinkSmoke.swift" \
  "$REPO_ROOT/app/Sources/App/AppSettings.swift" \
  "$REPO_ROOT/app/Sources/Output/OutputSink.swift" \
  -o "$TMP_DIR/wi005-output-sink-smoke"

"$TMP_DIR/wi005-output-sink-smoke"
