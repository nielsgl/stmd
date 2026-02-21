#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

cat > "$TMP_DIR/SmokeHarness.swift" <<'SWIFT'
import Foundation

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

private struct MockClipboardWriter: ClipboardWriting {
    func writeString(_ value: String) -> Bool {
        !value.isEmpty
    }
}

private struct MockAccessibilityTrustChecker: AccessibilityTrustChecking {
    let trusted: Bool

    func isTrusted() -> Bool {
        trusted
    }
}

private final class MockPaster: KeystrokePasting {
    private(set) var attempts = 0

    func pasteCommandV() -> Bool {
        attempts += 1
        return true
    }
}

@main
struct SmokeHarness {
    static func main() async {
        let tmpDir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["WI006_TMP"] ?? "")
        let envURL = tmpDir.appendingPathComponent(".env")
        let defaults = UserDefaults(suiteName: "wi006-smoke-\(UUID().uuidString)")!

        do {
            let initialEnv = """
            # existing comment
            DSPY_MODEL="openai/gpt-4o-mini"
            DSPY_API_BASE=""
            DSPY_API_KEY="initial-secret"
            UNRELATED_KEY="keep-me"
            STT_ENGINE_DEFAULT="whisperkit"
            """
            try initialEnv.write(to: envURL, atomically: true, encoding: .utf8)

            let dotEnvStore = DotEnvConfigStore(dotEnvPath: envURL)
            let settingsStore = AppSettingsStore(userDefaults: defaults, dotEnvStore: dotEnvStore)

            let loaded = settingsStore.load()
            expect(loaded.pasteMode == .autoPasteWhenTrusted, "default paste mode should auto-paste")
            expect(loaded.formatterAPIKey == "initial-secret", "formatter API key should load from .env")

            let updated = AppSettings(
                pasteMode: .clipboardOnly,
                formatterModel: "openai/gpt-4.1-mini",
                formatterAPIBase: "https://example.invalid/v1",
                formatterAPIKey: "next-secret"
            )
            try settingsStore.save(updated)

            let reloaded = settingsStore.load()
            expect(reloaded.pasteMode == .clipboardOnly, "paste mode should persist")
            expect(reloaded.formatterModel == "openai/gpt-4.1-mini", "formatter model should persist via .env")
            expect(reloaded.formatterAPIBase == "https://example.invalid/v1", "formatter api base should persist via .env")
            expect(reloaded.formatterAPIKey == "next-secret", "formatter key should persist via .env")

            let mergedEnv = try String(contentsOf: envURL, encoding: .utf8)
            expect(mergedEnv.contains("# existing comment"), "comments must be preserved")
            expect(mergedEnv.contains("UNRELATED_KEY=\"keep-me\""), "unrelated keys must be preserved")

            let paster = MockPaster()
            let sink = SystemOutputSink(
                pasteMode: .clipboardOnly,
                clipboardWriter: MockClipboardWriter(),
                accessibilityChecker: MockAccessibilityTrustChecker(trusted: true),
                paster: paster
            )

            let clipboardOnly = await sink.deliver(markdown: "hello")
            expect(!clipboardOnly.pasteAttempted, "clipboard-only mode must skip paste")
            expect(paster.attempts == 0, "clipboard-only mode should have zero paste attempts")

            sink.pasteMode = .autoPasteWhenTrusted
            let autoPaste = await sink.deliver(markdown: "hello")
            expect(autoPaste.pasteAttempted, "auto-paste mode must attempt paste")
            expect(paster.attempts == 1, "auto-paste mode should attempt paste once")

            let redacted = SecretRedactor.redact(
                "api_key=next-secret Authorization: Bearer supertoken",
                knownSecrets: ["next-secret"]
            )
            expect(!redacted.contains("next-secret"), "known API key should be redacted")
            expect(!redacted.contains("supertoken"), "bearer token should be redacted")

            try "STT_ENGINE_DEFAULT=\"not-a-real-engine\"\n".write(to: envURL, atomically: true, encoding: .utf8)
            do {
                _ = try TranscriptionEngineFactory.make(
                    environment: ["PATH": "/usr/bin:/bin"],
                    dotenvPath: envURL
                )
                expect(false, "invalid STT engine should throw")
            } catch {
                let message = error.localizedDescription
                expect(message.contains("Supported values"), "invalid STT diagnostics should include supported values")
                expect(message.contains("not-a-real-engine"), "invalid STT diagnostics should include bad value")
            }

            print("WI-006 smoke harness: PASS")
        } catch {
            fputs("FAIL: \(error)\n", stderr)
            exit(1)
        }
    }
}
SWIFT

swiftc \
  "$TMP_DIR/SmokeHarness.swift" \
  "$REPO_ROOT/app/Sources/App/AppSettings.swift" \
  "$REPO_ROOT/app/Sources/App/AppSettingsStore.swift" \
  "$REPO_ROOT/app/Sources/App/DotEnvConfigStore.swift" \
  "$REPO_ROOT/app/Sources/App/RuntimeConfigResolver.swift" \
  "$REPO_ROOT/app/Sources/App/SecretRedactor.swift" \
  "$REPO_ROOT/app/Sources/Hotkey/HotkeyManaging.swift" \
  "$REPO_ROOT/app/Sources/Output/OutputSink.swift" \
  "$REPO_ROOT/app/Sources/Transcription/TranscriptionEngine.swift" \
  "$REPO_ROOT/app/Sources/Transcription/TranscriptionError.swift" \
  "$REPO_ROOT/app/Sources/Transcription/TranscriptionCLIShared.swift" \
  "$REPO_ROOT/app/Sources/Transcription/WhisperKitEngine.swift" \
  "$REPO_ROOT/app/Sources/Transcription/SherpaOnnxEngine.swift" \
  "$REPO_ROOT/app/Sources/Transcription/TranscriptionEngineFactory.swift" \
  "$REPO_ROOT/app/Sources/Transcription/ParakeetCLIEngine.swift" \
  -o "$TMP_DIR/wi006-smoke"

WI006_TMP="$TMP_DIR" "$TMP_DIR/wi006-smoke"
