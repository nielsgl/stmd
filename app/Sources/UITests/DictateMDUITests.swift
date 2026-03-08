import Foundation
import XCTest

final class DictateMDUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    override func tearDownWithError() throws {
        app?.terminate()
    }

    func testOpenSettingsFromMenu() throws {
        let fixture = try makeFixture(modelIDs: ["parakeet-v3-int8"], includeDownloadArchive: false)
        launchApp(fixture: fixture, suiteSuffix: "open-settings")

        openMenuAndSettings()

        XCTAssertTrue(settingsWindow().waitForExistence(timeout: 5), "Settings window should open from menu action")
    }

    func testOnboardingVisibleWhenNoDownloadedModel() throws {
        let fixture = try makeFixture(modelIDs: ["parakeet-v3-int8"], includeDownloadArchive: false)
        launchApp(fixture: fixture, suiteSuffix: "onboarding-visible")

        openMenuAndSettings()

        XCTAssertTrue(app.staticTexts["Parakeet Onboarding"].waitForExistence(timeout: 5), "Onboarding should be visible when no model is installed")
    }

    func testModelCatalogShowsFixtureStateAndDownloadFeedback() throws {
        let fixture = try makeFixture(modelIDs: ["parakeet-v3-int8"], includeDownloadArchive: true)
        launchApp(fixture: fixture, suiteSuffix: "catalog-feedback")

        openMenuAndSettings()

        let downloadButton = app.buttons["Download"].firstMatch
        XCTAssertTrue(downloadButton.waitForExistence(timeout: 5), "Fixture model download button should exist")
        downloadButton.click()

        let useButton = app.buttons["Use"].firstMatch
        XCTAssertTrue(useButton.waitForExistence(timeout: 10), "Use button should appear after fixture model download completes")
    }

    func testPipelineModeTogglePersistsAcrossRelaunch() throws {
        let fixture = try makeFixture(modelIDs: ["parakeet-v3-int8"], includeDownloadArchive: false)
        let suiteSuffix = "pipeline-persistence"

        launchApp(fixture: fixture, suiteSuffix: suiteSuffix)
        openMenuAndSettings()

        let pipelinePicker = app.popUpButtons["stmd.settings.pipelineMode.picker"]
        XCTAssertTrue(pipelinePicker.waitForExistence(timeout: 5), "Pipeline mode picker should exist")
        pipelinePicker.click()
        app.menuItems["Transcribe only"].firstMatch.click()

        let saveButton = app.buttons["Save"].firstMatch
        XCTAssertTrue(saveButton.waitForExistence(timeout: 5), "Save button should exist")
        saveButton.click()

        app.terminate()

        launchApp(fixture: fixture, suiteSuffix: suiteSuffix)
        openMenuAndSettings()

        let relaunchedPicker = app.popUpButtons["stmd.settings.pipelineMode.picker"]
        XCTAssertTrue(relaunchedPicker.waitForExistence(timeout: 5), "Pipeline mode picker should exist after relaunch")
        let currentValue = String(describing: relaunchedPicker.value ?? "")
        XCTAssertTrue(currentValue.localizedCaseInsensitiveContains("Transcribe only"), "Pipeline mode should persist across relaunch")
    }

    private func launchApp(fixture: URL, suiteSuffix: String) {
        app.launchEnvironment["STMD_UI_TEST_MODE"] = "1"
        app.launchEnvironment["STMD_UI_TEST_FIXTURE_DIR"] = fixture.path
        app.launchEnvironment["STMD_UI_TEST_DISABLE_AUTODOWNLOAD"] = "1"
        app.launchEnvironment["STMD_UI_TEST_USERDEFAULTS_SUITE"] = "stmd.wi009.\(suiteSuffix)"
        app.launch()
    }

    private func settingsWindow() -> XCUIElement {
        app.windows["DictateMD Settings"]
    }

    private func openMenuAndSettings() {
        if settingsWindow().waitForExistence(timeout: 2) {
            return
        }

        let statusItem = app.menuBars.statusItems["DictateMD"].firstMatch
        if statusItem.waitForExistence(timeout: 5) {
            statusItem.click()
        } else {
            let systemUI = XCUIApplication(bundleIdentifier: "com.apple.systemuiserver")
            let systemStatusItem = systemUI.menuBars.statusItems["DictateMD"].firstMatch
            XCTAssertTrue(systemStatusItem.waitForExistence(timeout: 5), "Menu bar status item should exist before opening settings")
            systemStatusItem.click()
        }

        let openSettingsButton = app.buttons["stmd.menu.openSettings"]
        XCTAssertTrue(openSettingsButton.waitForExistence(timeout: 5), "Open Settings menu action should exist")
        openSettingsButton.click()
    }

    private func makeFixture(modelIDs: [String], includeDownloadArchive: Bool) throws -> URL {
        let fm = FileManager.default
        let fixtureRoot = fm.temporaryDirectory.appendingPathComponent("dictatemd-wi009-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: fixtureRoot, withIntermediateDirectories: true)

        let cacheDir = fixtureRoot.appendingPathComponent("model-cache", isDirectory: true)
        try fm.createDirectory(at: cacheDir, withIntermediateDirectories: true)

        let dotenvPath = fixtureRoot.appendingPathComponent(".env")
        try "".write(to: dotenvPath, atomically: true, encoding: .utf8)

        var modelObjects: [String] = []

        for modelID in modelIDs {
            let archiveURL: URL
            if includeDownloadArchive {
                archiveURL = try makeModelArchive(root: fixtureRoot, modelID: modelID)
            } else {
                archiveURL = fixtureRoot.appendingPathComponent("missing-\(modelID).tar.bz2")
            }

            let modelObject = """
            {
              "id": "\(modelID)",
              "name": "\(modelID)",
              "engine_type": "sherpaOnnxParakeet",
              "size_mb": 1,
              "download_url": "\(archiveURL.absoluteString)",
              "sha256": "",
              "local_folder_name": "\(modelID)"
            }
            """
            modelObjects.append(modelObject)
        }

        let manifest = """
        {
          "version": "1.0",
          "recommended_model_id": "\(modelIDs.first ?? "parakeet-v3-int8")",
          "models": [
            \(modelObjects.joined(separator: ",\n"))
          ]
        }
        """

        let manifestPath = fixtureRoot.appendingPathComponent("parakeet-manifest.json")
        try manifest.write(to: manifestPath, atomically: true, encoding: .utf8)

        return fixtureRoot
    }

    private func makeModelArchive(root: URL, modelID: String) throws -> URL {
        let fm = FileManager.default
        let sourceRoot = root.appendingPathComponent("source-\(modelID)", isDirectory: true)
        let nested = sourceRoot.appendingPathComponent(modelID, isDirectory: true)
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        try "nemo".write(to: nested.appendingPathComponent("model.nemo"), atomically: true, encoding: .utf8)

        let archiveURL = root.appendingPathComponent("\(modelID).tar.bz2")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.arguments = ["-cjf", archiveURL.path, "-C", sourceRoot.path, modelID]
        try process.run()
        process.waitUntilExit()

        if process.terminationStatus != 0 {
            throw NSError(domain: "DictateMDUITests", code: Int(process.terminationStatus), userInfo: [NSLocalizedDescriptionKey: "Failed to create fixture archive"])
        }

        return archiveURL
    }
}
