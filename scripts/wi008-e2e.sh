#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

FAKE_BIN="$TMP_DIR/bin"
mkdir -p "$FAKE_BIN"

cat > "$FAKE_BIN/sherpa-onnx-offline" <<'SHERPA'
#!/usr/bin/env bash
set -euo pipefail
echo '{"transcript":"parakeet transcript"}'
SHERPA

cat > "$FAKE_BIN/fake-formatter" <<'FORMATTER'
#!/usr/bin/env bash
set -euo pipefail
cat >/dev/null
echo '{"markdown":"# Structured\n- parakeet transcript","debug_transcript":"parakeet transcript","meta":{"provider":"fake"}}'
FORMATTER

chmod +x "$FAKE_BIN/sherpa-onnx-offline" "$FAKE_BIN/fake-formatter"

MODEL_DIR="$TMP_DIR/model"
mkdir -p "$MODEL_DIR"
printf 'x' > "$MODEL_DIR/encoder.onnx"
printf 'x' > "$MODEL_DIR/decoder.onnx"
printf 'x' > "$MODEL_DIR/joiner.onnx"
printf 'token\n' > "$MODEL_DIR/tokens.txt"

AUDIO_FILE="$TMP_DIR/input.wav"
printf 'RIFF' > "$AUDIO_FILE"

DOWNLOAD_SOURCE="$TMP_DIR/download-source/parakeet-v3-int8"
mkdir -p "$DOWNLOAD_SOURCE"
printf 'nemo' > "$DOWNLOAD_SOURCE/model.nemo"

DOWNLOAD_ARCHIVE="$TMP_DIR/parakeet-v3-int8.tar.bz2"
tar -cjf "$DOWNLOAD_ARCHIVE" -C "$TMP_DIR/download-source" "parakeet-v3-int8"

MANIFEST_PATH="$TMP_DIR/parakeet-manifest.json"
cat > "$MANIFEST_PATH" <<MANIFEST
{
  "version": "1.0",
  "recommended_model_id": "parakeet-v3-int8",
  "models": [
    {
      "id": "parakeet-v3-int8",
      "name": "Parakeet V3 int8",
      "engine_type": "sherpaOnnxParakeet",
      "size_mb": 1,
      "download_url": "file://$DOWNLOAD_ARCHIVE",
      "sha256": "",
      "local_folder_name": "parakeet-v3-int8"
    }
  ]
}
MANIFEST

CACHE_DIR="$TMP_DIR/model-cache"

cat > "$TMP_DIR/WI008E2E.swift" <<'SWIFT'
import Foundation

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

@main
struct WI008E2E {
    static func main() async {
        let env = ProcessInfo.processInfo.environment
        let tmp = env["WI008_TMP"] ?? ""
        let fakeBin = env["WI008_FAKE_BIN"] ?? ""
        let modelDir = env["WI008_MODEL_DIR"] ?? ""
        let audioPath = env["WI008_AUDIO_FILE"] ?? ""
        let manifestPath = env["WI008_MANIFEST_PATH"] ?? ""
        let cacheDir = env["WI008_CACHE_DIR"] ?? ""

        do {
            // 1) Manifest fallback should resolve embedded catalog even if explicit path is invalid.
            var manifestEnv: [String: String] = env
            manifestEnv["STMD_MODEL_MANIFEST_PATH"] = "\(tmp)/missing-manifest.json"
            let catalog = try ModelCatalogLoader.loadManifest(environment: manifestEnv)
            expect(catalog.recommendedModelID == "parakeet-v3-int8", "embedded manifest should provide recommended model")
            expect(!catalog.models.isEmpty, "embedded manifest should include model entries")

            // 2) ModelManager should download and extract .tar.bz2 archives from manifest URLs.
            let modelManagerEnv: [String: String] = [
                "STMD_MODEL_MANIFEST_PATH": manifestPath,
                "STMD_MODEL_CACHE_DIR": cacheDir,
            ]
            let modelManager = ModelManager(environment: modelManagerEnv)
            try await modelManager.downloadModel(id: "parakeet-v3-int8", progress: nil)
            let localModelPath = try modelManager.localModelPath(for: "parakeet-v3-int8")
            expect(localModelPath?.hasSuffix("model.nemo") == true, "downloaded tar.bz2 should extract model.nemo")

            // 3) Sherpa engine should work with sherpa-onnx-offline (no parakeet_cli dependency).
            let sttEnv: [String: String] = [
                "PATH": "\(fakeBin):/usr/bin:/bin",
                "SHERPA_ONNX_MODEL_PATH": modelDir,
                "SHERPA_ONNX_CLI_PATH": "",
            ]
            let sherpa = SherpaOnnxEngine(environment: sttEnv)
            let transcript = try await sherpa.transcribe(audioURL: URL(fileURLWithPath: audioPath))
            expect(transcript == "parakeet transcript", "sherpa transcript should parse correctly")

            guard let sttDiagnostics = sherpa.lastDiagnostics else {
                fputs("FAIL: missing sherpa diagnostics\n", stderr)
                exit(1)
            }
            expect(sttDiagnostics.arguments.contains("--model-type"), "sherpa arguments should include model-type")
            expect(sttDiagnostics.arguments.contains("nemo_transducer"), "sherpa arguments should target nemo_transducer")

            // 4) Formatter subprocess integration.
            let formatterEnv: [String: String] = [
                "FORMATTER_CMD": "\(fakeBin)/fake-formatter",
                "PATH": "\(fakeBin):/usr/bin:/bin",
                "FORMATTER_PROJECT_ROOT": tmp,
            ]
            let formatter = DSPySubprocessFormatter(environment: formatterEnv)
            let formatted = try await formatter.format(transcript: transcript)
            expect(formatted.markdown.contains("Structured"), "formatter markdown should be returned")
            expect(formatted.debugTranscript == "parakeet transcript", "debug transcript should be returned")

            // 5) Sidecar artifacts should be written and secrets redacted.
            let recordingURL = URL(fileURLWithPath: tmp).appendingPathComponent("run.wav")
            try Data([0x00, 0x01]).write(to: recordingURL)

            let writer = RunArtifactWriter()
            writer.writeArtifacts(
                recordingURL: recordingURL,
                transcriptPayload: [
                    "transcript": transcript,
                    "stderr": "api_key=sk-test-secret",
                ],
                formatterPayload: [
                    "markdown": formatted.markdown,
                    "pipeline_mode": PipelineMode.transcribeThenFormat.rawValue,
                ],
                metricsPayload: [
                    "download_duration_ms": 10,
                    "model_prepare_duration_ms": 20,
                    "transcription_duration_ms": 30,
                    "formatting_duration_ms": 40,
                    "delivery_duration_ms": 50,
                    "stop_to_done_duration_ms": 60,
                    "cache_hit": true,
                    "selected_model_id": "parakeet-v3-int8",
                ]
            )

            let transcriptSidecar = URL(fileURLWithPath: tmp).appendingPathComponent("run.transcript.json")
            let formatterSidecar = URL(fileURLWithPath: tmp).appendingPathComponent("run.formatter.json")
            let metricsSidecar = URL(fileURLWithPath: tmp).appendingPathComponent("run.metrics.json")

            expect(FileManager.default.fileExists(atPath: transcriptSidecar.path), "transcript sidecar should exist")
            expect(FileManager.default.fileExists(atPath: formatterSidecar.path), "formatter sidecar should exist")
            expect(FileManager.default.fileExists(atPath: metricsSidecar.path), "metrics sidecar should exist")

            let transcriptText = try String(contentsOf: transcriptSidecar, encoding: .utf8)
            expect(!transcriptText.contains("sk-test-secret"), "secrets should be redacted in transcript sidecar")
            expect(transcriptText.contains("[REDACTED]"), "redaction marker should be present")

            let metricsData = try Data(contentsOf: metricsSidecar)
            let metricsJSON = try JSONSerialization.jsonObject(with: metricsData) as? [String: Any]
            expect((metricsJSON?["selected_model_id"] as? String) == "parakeet-v3-int8", "metrics should include selected_model_id")
            expect((metricsJSON?["cache_hit"] as? Bool) == true, "metrics should include cache_hit")

            print("WI-008 e2e smoke: PASS")
        } catch {
            fputs("FAIL: unexpected error: \(error)\n", stderr)
            exit(1)
        }
    }
}
SWIFT

swiftc \
  "$TMP_DIR/WI008E2E.swift" \
  "$REPO_ROOT/app/Sources/App/SecretRedactor.swift" \
  "$REPO_ROOT/app/Sources/App/AppSettings.swift" \
  "$REPO_ROOT/app/Sources/App/ModelCatalog.swift" \
  "$REPO_ROOT/app/Sources/App/ModelManager.swift" \
  "$REPO_ROOT/app/Sources/App/RunArtifactWriter.swift" \
  "$REPO_ROOT/app/Sources/Formatting/FormatterEngine.swift" \
  "$REPO_ROOT/app/Sources/Formatting/FormatterError.swift" \
  "$REPO_ROOT/app/Sources/Formatting/DSPySubprocessFormatter.swift" \
  "$REPO_ROOT/app/Sources/Transcription/TranscriptionEngine.swift" \
  "$REPO_ROOT/app/Sources/Transcription/TranscriptionError.swift" \
  "$REPO_ROOT/app/Sources/Transcription/TranscriptionCLIShared.swift" \
  "$REPO_ROOT/app/Sources/Transcription/ManagedSherpaRuntime.swift" \
  "$REPO_ROOT/app/Sources/Transcription/SherpaOnnxEngine.swift" \
  -o "$TMP_DIR/wi008-e2e"

WI008_TMP="$TMP_DIR" \
WI008_FAKE_BIN="$FAKE_BIN" \
WI008_MODEL_DIR="$MODEL_DIR" \
WI008_AUDIO_FILE="$AUDIO_FILE" \
WI008_MANIFEST_PATH="$MANIFEST_PATH" \
WI008_CACHE_DIR="$CACHE_DIR" \
"$TMP_DIR/wi008-e2e"
