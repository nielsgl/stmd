#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

FAKE_BIN="$TMP_DIR/bin"
mkdir -p "$FAKE_BIN"

cat > "$FAKE_BIN/whisperkit-cli" <<'WHISPER'
#!/usr/bin/env bash
set -euo pipefail
mode="${WHISPER_FAKE_MODE:-ok}"
case "$mode" in
  ok)
    echo "whisper transcript"
    ;;
  malformed)
    echo ""
    ;;
  runtime)
    echo "whisper runtime exploded" >&2
    exit 17
    ;;
  json)
    echo '{"text":"whisper json transcript"}'
    ;;
  *)
    echo "unknown mode: $mode" >&2
    exit 3
    ;;
esac
WHISPER

cat > "$FAKE_BIN/parakeet_cli" <<'PARAKEET'
#!/usr/bin/env bash
set -euo pipefail
mode="${PARAKEET_FAKE_MODE:-ok}"
case "$mode" in
  ok)
    echo "sherpa transcript"
    ;;
  malformed)
    echo "{}"
    ;;
  runtime)
    echo "sherpa runtime exploded" >&2
    exit 23
    ;;
  json)
    echo '{"transcript":"sherpa json transcript"}'
    ;;
  *)
    echo "unknown mode: $mode" >&2
    exit 3
    ;;
esac
PARAKEET

chmod +x "$FAKE_BIN/whisperkit-cli" "$FAKE_BIN/parakeet_cli"

MODEL_FILE="$TMP_DIR/model.bin"
printf 'model' > "$MODEL_FILE"

cat > "$TMP_DIR/SmokeHarness.swift" <<'SWIFT'
import Foundation

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

func expectThrows(_ message: String, _ operation: () async throws -> Void, validate: (Error) -> Bool) async {
    do {
        try await operation()
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    } catch {
        if !validate(error) {
            fputs("FAIL: \(message) -> unexpected error: \(error)\n", stderr)
            exit(1)
        }
    }
}

@main
struct SmokeHarness {
    static func main() async {
        let fakeBin = ProcessInfo.processInfo.environment["WI007_FAKE_BIN"] ?? ""
        let modelPath = ProcessInfo.processInfo.environment["WI007_MODEL_PATH"] ?? ""
        let tmpPath = ProcessInfo.processInfo.environment["WI007_TMP"] ?? ""

        var baseEnv: [String: String] = [
            "PATH": "\(fakeBin):/bin:/usr/bin",
            "WHISPERKIT_MODEL": "large-v3",
            "SHERPA_ONNX_MODEL_PATH": modelPath,
            "PARAKEET_MODEL_PATH": modelPath,
        ]

        do {
            let engine = try TranscriptionEngineFactory.make(environment: baseEnv)
            expect(String(describing: type(of: engine)) == "WhisperKitEngine", "default engine should be WhisperKitEngine")

            baseEnv["STT_ENGINE_DEFAULT"] = "sherpaOnnxParakeet"
            let sherpaEngine = try TranscriptionEngineFactory.make(environment: baseEnv)
            expect(String(describing: type(of: sherpaEngine)) == "SherpaOnnxEngine", "env-selected engine should be SherpaOnnxEngine")

            let overrideEngine = try TranscriptionEngineFactory.make(engineOverride: .whisperkit, environment: baseEnv)
            expect(String(describing: type(of: overrideEngine)) == "WhisperKitEngine", "runtime override must win over env")

            let dotenvURL = URL(fileURLWithPath: tmpPath).appendingPathComponent(".env")
            try "STT_ENGINE_DEFAULT=sherpaOnnxParakeet\n".write(to: dotenvURL, atomically: true, encoding: .utf8)

            var processPrefersWhisper = baseEnv
            processPrefersWhisper["STT_ENGINE_DEFAULT"] = "whisperkit"
            let dotenvEngine = try TranscriptionEngineFactory.make(environment: processPrefersWhisper, dotenvPath: dotenvURL)
            expect(String(describing: type(of: dotenvEngine)) == "SherpaOnnxEngine", ".env must override process env")

            let audioURL = URL(fileURLWithPath: tmpPath).appendingPathComponent("dummy.wav")
            try Data().write(to: audioURL)

            var whisperEnv = baseEnv
            whisperEnv["WHISPERKIT_CLI_PATH"] = ""
            whisperEnv["WHISPER_FAKE_MODE"] = "ok"
            let whisper = WhisperKitEngine(environment: whisperEnv)
            let whisperText = try await whisper.transcribe(audioURL: audioURL)
            expect(whisperText == "whisper transcript", "whisper happy path transcript")
            expect((whisper as TranscriptionEngineStatusHinting).shouldShowModelPreparationState, "model-id should show model preparation state")

            var whisperLocalModelPathEnv = baseEnv
            whisperLocalModelPathEnv["WHISPERKIT_MODEL_PATH"] = modelPath
            let whisperLocalModelPath = WhisperKitEngine(environment: whisperLocalModelPathEnv)
            expect(!(whisperLocalModelPath as TranscriptionEngineStatusHinting).shouldShowModelPreparationState, "explicit model-path should skip model preparation state")

            var whisperPathInModelEnv = baseEnv
            whisperPathInModelEnv["WHISPERKIT_MODEL"] = modelPath
            let whisperPathInModel = WhisperKitEngine(environment: whisperPathInModelEnv)
            expect(!(whisperPathInModel as TranscriptionEngineStatusHinting).shouldShowModelPreparationState, "path-like WHISPERKIT_MODEL should skip model preparation state")

            var whisperDefaultModelEnv = baseEnv
            whisperDefaultModelEnv["WHISPERKIT_MODEL"] = ""
            let whisperDefaultModel = WhisperKitEngine(environment: whisperDefaultModelEnv)
            let whisperDefaultModelText = try await whisperDefaultModel.transcribe(audioURL: audioURL)
            expect(whisperDefaultModelText == "whisper transcript", "missing WHISPERKIT_MODEL should fall back to default model id")

            whisperEnv["WHISPER_FAKE_MODE"] = "runtime"
            await expectThrows("whisper runtime failure maps taxonomy", {
                _ = try await WhisperKitEngine(environment: whisperEnv).transcribe(audioURL: audioURL)
            }, validate: { error in
                guard case let TranscriptionError.runtimeFailure(code, _) = error else { return false }
                return code == 17
            })

            whisperEnv["WHISPER_FAKE_MODE"] = "malformed"
            await expectThrows("whisper malformed output maps taxonomy", {
                _ = try await WhisperKitEngine(environment: whisperEnv).transcribe(audioURL: audioURL)
            }, validate: { error in
                guard case TranscriptionError.malformedOutput = error else { return false }
                return true
            })

            var sherpaEnv = baseEnv
            sherpaEnv["SHERPA_ONNX_CLI_PATH"] = "parakeet_cli"
            sherpaEnv["PARAKEET_FAKE_MODE"] = "json"
            let sherpa = SherpaOnnxEngine(environment: sherpaEnv)
            let sherpaText = try await sherpa.transcribe(audioURL: audioURL)
            expect(sherpaText == "sherpa json transcript", "sherpa json transcript parsing")

            sherpaEnv["PARAKEET_FAKE_MODE"] = "runtime"
            await expectThrows("sherpa runtime failure maps taxonomy", {
                _ = try await SherpaOnnxEngine(environment: sherpaEnv).transcribe(audioURL: audioURL)
            }, validate: { error in
                guard case let TranscriptionError.runtimeFailure(code, _) = error else { return false }
                return code == 23
            })

            var cliMissingEnv = baseEnv
            cliMissingEnv["PATH"] = ""
            cliMissingEnv["WHISPERKIT_CLI_PATH"] = "\(tmpPath)/definitely-missing-whisperkit-cli"
            await expectThrows("cli missing taxonomy", {
                _ = try await WhisperKitEngine(environment: cliMissingEnv).transcribe(audioURL: audioURL)
            }, validate: { error in
                guard case TranscriptionError.cliMissing = error else { return false }
                return true
            })

            var modelMissingEnv = baseEnv
            modelMissingEnv["WHISPERKIT_MODEL"] = "\(tmpPath)/missing-local-model"
            await expectThrows("model missing taxonomy", {
                _ = try await WhisperKitEngine(environment: modelMissingEnv).transcribe(audioURL: audioURL)
            }, validate: { error in
                guard case TranscriptionError.modelMissing = error else { return false }
                return true
            })

            print("WI-007 smoke harness: PASS")
        } catch {
            fputs("FAIL: unexpected top-level error: \(error)\n", stderr)
            exit(1)
        }
    }
}
SWIFT

swiftc \
  "$TMP_DIR/SmokeHarness.swift" \
  "$REPO_ROOT/app/Sources/App/RuntimeConfigResolver.swift" \
  "$REPO_ROOT/app/Sources/App/SecretRedactor.swift" \
  "$REPO_ROOT/app/Sources/Transcription/TranscriptionEngine.swift" \
  "$REPO_ROOT/app/Sources/Transcription/TranscriptionError.swift" \
  "$REPO_ROOT/app/Sources/Transcription/TranscriptionCLIShared.swift" \
  "$REPO_ROOT/app/Sources/Transcription/ManagedSherpaRuntime.swift" \
  "$REPO_ROOT/app/Sources/Transcription/WhisperKitEngine.swift" \
  "$REPO_ROOT/app/Sources/Transcription/SherpaOnnxEngine.swift" \
  "$REPO_ROOT/app/Sources/Transcription/TranscriptionEngineFactory.swift" \
  "$REPO_ROOT/app/Sources/Transcription/ParakeetCLIEngine.swift" \
  -o "$TMP_DIR/wi007-smoke"

WI007_FAKE_BIN="$FAKE_BIN" \
WI007_MODEL_PATH="$MODEL_FILE" \
WI007_TMP="$TMP_DIR" \
"$TMP_DIR/wi007-smoke"
