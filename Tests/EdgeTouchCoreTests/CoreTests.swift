import XCTest
@testable import EdgeTouchCore

final class ClassifierTests: XCTestCase {
    /// Feeds one finger along a straight line and returns the summed delta.
    private func swipe(_ c: inout EdgeZoneClassifier, from: (Double, Double), to: (Double, Double),
                       duration: Double = 0.3, modifiers: Set<ModifierKey> = []) -> Double {
        var total = 0.0
        for i in 0...20 {
            let f = Double(i) / 20
            let p = TouchPoint(id: 1, x: from.0 + (to.0 - from.0) * f, y: from.1 + (to.1 - from.1) * f)
            total += c.process([p], at: duration * f, modifiers: modifiers)?.delta ?? 0
        }
        return total
    }

    func testRightEdgeSwipeAdjusts() {
        var c = EdgeZoneClassifier(config: AppConfig())
        let total = swipe(&c, from: (0.97, 0.2), to: (0.97, 0.8))
        XCTAssertGreaterThan(total, 0.4)
        XCTAssertLessThanOrEqual(total, 0.6)
        XCTAssertTrue(c.isCapturing)
        _ = c.process([], at: 1)
        XCTAssertFalse(c.isCapturing)
    }

    func testInteriorStartIsNeverHijacked() {
        var c = EdgeZoneClassifier(config: AppConfig())
        XCTAssertEqual(swipe(&c, from: (0.5, 0.2), to: (0.99, 0.8)), 0)
        XCTAssertFalse(c.isCapturing)
    }

    func testShortTapAndTinyTravelIgnored() {
        var c = EdgeZoneClassifier(config: AppConfig())
        XCTAssertEqual(swipe(&c, from: (0.02, 0.2), to: (0.02, 0.8), duration: 0.05), 0)
        _ = c.process([], at: 1)
        XCTAssertEqual(swipe(&c, from: (0.02, 0.50), to: (0.02, 0.52)), 0)
    }

    func testInwardMovementReleasesPointer() {
        var c = EdgeZoneClassifier(config: AppConfig())
        XCTAssertEqual(swipe(&c, from: (0.02, 0.5), to: (0.4, 0.52)), 0)
        XCTAssertFalse(c.isCapturing)
    }

    func testThreeFingersIgnored() {
        var c = EdgeZoneClassifier(config: AppConfig())
        let three = (1...3).map { TouchPoint(id: $0, x: 0.02, y: 0.2 * Double($0)) }
        XCTAssertNil(c.process(three, at: 0))
        XCTAssertFalse(c.isCapturing)
    }

    func testModifierInversionAndTopAxis() {
        var config = AppConfig()
        config.top.modifier = .option
        config.top.inverted = true
        var c = EdgeZoneClassifier(config: config)
        XCTAssertEqual(swipe(&c, from: (0.3, 0.97), to: (0.7, 0.97)), 0)
        _ = c.process([], at: 1)
        XCTAssertLessThan(swipe(&c, from: (0.3, 0.97), to: (0.7, 0.97), modifiers: [.option]), 0)
    }

    func testTwoFingerModeAcceptsLateSecondFinger() {
        var config = AppConfig()
        config.fingerMode = .two
        var c = EdgeZoneClassifier(config: config)
        let a = TouchPoint(id: 1, x: 0.98, y: 0.3)
        _ = c.process([a], at: 0)
        _ = c.process([a, TouchPoint(id: 2, x: 0.96, y: 0.4)], at: 0.02)
        XCTAssertTrue(c.isCapturing)
        _ = c.process([TouchPoint(id: 1, x: 0.98, y: 0.4), TouchPoint(id: 2, x: 0.96, y: 0.5)], at: 0.1)
        XCTAssertTrue(c.isEngaged)
    }

    func testBottomCornerDoubleTapDetectionAndPriority() {
        var config = AppConfig()
        config.cornerSize = 0.12
        config.bottomLeft.enabled = true
        config.bottomLeft.action = .openApp
        config.bottomRight.enabled = true
        config.bottomRight.action = .toggleMute
        var c = EdgeZoneClassifier(config: config)

        // Corner takes priority over left edge strip.
        XCTAssertEqual(c.corner(x: 0.04, y: 0.05), .bottomLeft)
        XCTAssertNil(c.zone(x: 0.04, y: 0.05))

        // First quick tap in bottom-left.
        _ = c.process([TouchPoint(id: 1, x: 0.04, y: 0.05)], at: 1.00)
        XCTAssertFalse(c.isCapturing)
        _ = c.process([], at: 1.08)
        XCTAssertNil(c.consumeDoubleTap())

        // Second quick tap within 350ms triggers bottomLeft double-tap.
        _ = c.process([TouchPoint(id: 2, x: 0.045, y: 0.052)], at: 1.25)
        _ = c.process([], at: 1.32)
        XCTAssertEqual(c.consumeDoubleTap(), .bottomLeft)
        XCTAssertNil(c.consumeDoubleTap())

        // Tap too slow (>= 220ms) does not count.
        _ = c.process([TouchPoint(id: 3, x: 0.95, y: 0.05)], at: 2.00)
        _ = c.process([], at: 2.30)
        _ = c.process([TouchPoint(id: 4, x: 0.95, y: 0.05)], at: 2.40)
        _ = c.process([], at: 2.46)
        XCTAssertNil(c.consumeDoubleTap())

        // Mismatched corners do not pair up.
        _ = c.process([TouchPoint(id: 5, x: 0.04, y: 0.05)], at: 3.00)
        _ = c.process([], at: 3.05)
        _ = c.process([TouchPoint(id: 6, x: 0.95, y: 0.05)], at: 3.20)
        _ = c.process([], at: 3.25)
        XCTAssertNil(c.consumeDoubleTap())

        // Valid double-tap in bottom-right triggers bottomRight.
        _ = c.process([TouchPoint(id: 7, x: 0.95, y: 0.05)], at: 3.45)
        _ = c.process([], at: 3.51)
        XCTAssertEqual(c.consumeDoubleTap(), .bottomRight)
    }

    func testDisabledOrNoneCornerFallsThroughToEdgeStrip() {
        var config = AppConfig()
        config.bottomLeft.enabled = true
        config.bottomLeft.action = .none
        let c = EdgeZoneClassifier(config: config)
        XCTAssertNil(c.corner(x: 0.04, y: 0.04))
        XCTAssertEqual(c.zone(x: 0.04, y: 0.04), .left)
    }
}

final class StoreTests: XCTestCase {
    private func tempDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    func testDedupeCapPinAndPersistence() {
        let dir = tempDirectory()
        let store = ClipboardStore(directory: dir, maxItems: 2, retentionDays: 30)
        store.add(ClipItem(kind: .text, text: "keep"))
        store.togglePin(store.items[0].id)
        for t in ["a", "b", "a", "c"] { store.add(ClipItem(kind: .text, text: t)) }
        XCTAssertEqual(store.items.map(\.text), ["c", "a", "keep"])
        XCTAssertEqual(ClipboardStore(directory: dir).items.map(\.text), ["c", "a", "keep"])
    }

    func testRetentionExpiresOnlyUnpinned() {
        let store = ClipboardStore(directory: tempDirectory(), retentionDays: 1)
        store.add(ClipItem(kind: .text, text: "old", date: Date(timeIntervalSinceNow: -200_000)))
        XCTAssertTrue(store.items.isEmpty)
    }

    func testPrivacyFilterAndClassification() {
        XCTAssertTrue(PrivacyFilter.shouldIgnore(
            types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"],
            enabled: true, extra: []))
        XCTAssertFalse(PrivacyFilter.shouldIgnore(
            types: ["public.utf8-plain-text"], enabled: true, extra: []))
        XCTAssertEqual(PrivacyFilter.classify("https://example.com"), .url)
        XCTAssertEqual(PrivacyFilter.classify("git status"), .command)
        XCTAssertEqual(PrivacyFilter.classify("hello there"), .text)
    }

    func testPlaceholders() {
        let r = Placeholders.expand("{{date}} [{{cursor}}] {{clipboard}} {{nope}}",
                                    clipboard: "{{date}}",
                                    now: Date(timeIntervalSince1970: 0),
                                    timeZone: TimeZone(identifier: "UTC")!)
        XCTAssertEqual(r.text, "1970-01-01 [] {{date}} {{nope}}")
        XCTAssertEqual(r.charactersAfterCursor, "] {{date}} {{nope}}".count)
    }

    func testLegacySnippetMigrationToUnfiledFolder() {
        let dir = tempDirectory()
        let file = dir.appendingPathComponent("snippets.json")
        let legacy = [Snippet(title: "Hello", body: "world", tags: ["test"])]
        JSONFile.save(legacy, to: file)

        let store = SnippetCommandStore(directory: dir)
        XCTAssertEqual(store.folders.count, 1)
        XCTAssertEqual(store.folders[0].title, "Unfiled")
        XCTAssertEqual(store.folders[0].snippets.count, 1)
        XCTAssertEqual(store.folders[0].snippets[0].title, "Hello")
        XCTAssertEqual(store.folders[0].snippets[0].folderID, store.folders[0].id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.appendingPathExtension("bak").path))
    }

    func testFolderCRUDAndSnippetMove() {
        let dir = tempDirectory()
        let store = SnippetCommandStore(directory: dir)
        let f1 = store.addFolder(title: "GIT")
        let f2 = store.addFolder(title: "STUDY")
        let s = Snippet(title: "Status", body: "git status")
        store.upsert(s, in: f1.id)
        XCTAssertEqual(store.search("git").count, 1)

        store.moveSnippet(id: s.id, toFolder: f2.id, at: 0)
        XCTAssertTrue(store.folders.first(where: { $0.id == f1.id })!.snippets.isEmpty)
        XCTAssertEqual(store.folders.first(where: { $0.id == f2.id })!.snippets.map(\.id), [s.id])

        store.renameFolder(f2.id, to: "PROMPTS")
        store.setFolderEnabled(f2.id, false)
        store.moveFolder(id: f2.id, toIndex: 0)

        let reloaded = SnippetCommandStore(directory: dir)
        XCTAssertEqual(reloaded.folders[0].title, "PROMPTS")
        XCTAssertFalse(reloaded.folders[0].isEnabled)
        XCTAssertEqual(reloaded.snippets.map(\.title), ["Status"])
    }

    func testClipyXMLRoundTrip() throws {
        let xml = """
        <?xml version="1.0" encoding="utf-8" standalone="no"?>
        <folders>
            <folder>
                <title>PROMPTS</title>
                <snippets>
                    <snippet>
                        <title>SUMMARIZE</title>
                        <content>Summarize &lt;this&gt; &amp; highlight key points.</content>
                    </snippet>
                </snippets>
            </folder>
            <folder>
                <title>STUDY</title>
                <snippets>
                    <snippet>
                        <title>SOL SIMPLE</title>
                        <content><![CDATA[Explain step by step\nwith examples.]]></content>
                    </snippet>
                </snippets>
            </folder>
        </folders>
        """
        let parsed = try ClipyXMLCodec.parse(Data(xml.utf8))
        XCTAssertEqual(parsed.count, 2)
        XCTAssertEqual(parsed[0].title, "PROMPTS")
        XCTAssertEqual(parsed[0].snippets[0].body, "Summarize <this> & highlight key points.")
        XCTAssertEqual(parsed[1].title, "STUDY")
        XCTAssertEqual(parsed[1].snippets[0].body, "Explain step by step\nwith examples.")

        let exported = ClipyXMLCodec.encode(parsed)
        let reparsed = try ClipyXMLCodec.parse(exported)
        XCTAssertEqual(reparsed.map(\.title), ["PROMPTS", "STUDY"])
        XCTAssertEqual(reparsed[0].snippets[0].body, "Summarize <this> & highlight key points.")
    }

    func testConfigBackwardsCompatibleDecode() throws {
        let oldJSON = #"{"edgeControlsEnabled":false,"showHUD":false,"maxItems":50}"#
        let decoded = try JSONDecoder().decode(AppConfig.self, from: Data(oldJSON.utf8))
        XCTAssertFalse(decoded.edgeControlsEnabled)
        XCTAssertFalse(decoded.showHUD)
        XCTAssertEqual(decoded.maxItems, 50)
        XCTAssertEqual(decoded.fingerMode, .either)
        XCTAssertEqual(decoded.menuItemsPerFolder, 10)
        XCTAssertEqual(decoded.menuFolderCount, 3)
        XCTAssertEqual(decoded.menuTitleLength, 40)
        XCTAssertFalse(decoded.confirmClearHistory)
        XCTAssertTrue(decoded.ignoreTouchesWhileTyping)
    }

    func testArchiveExportImportAndPerItemEnableAndFolderShortcut() throws {
        let srcDir = tempDirectory()
        let src = SnippetCommandStore(directory: srcDir)
        let folder = src.addFolder(title: "GIT")
        let hotkey = HotkeySpec(keyCode: 5, modifiers: HotkeySpec.control | HotkeySpec.option, keyLabel: "G")
        src.setFolderShortcut(folder.id, hotkey)
        var s = Snippet(title: "Status", body: "git status")
        s.isEnabled = false
        src.upsert(s, in: folder.id)

        let data = try src.exportArchiveData()

        let dstDir = tempDirectory()
        let dst = SnippetCommandStore(directory: dstDir)
        let report = try dst.importArchiveData(data)
        XCTAssertEqual(report.snippetsAdded, 1)
        XCTAssertEqual(report.foldersInFile, 1)
        XCTAssertEqual(dst.folders.count, 1)
        XCTAssertEqual(dst.folders[0].title, "GIT")
        XCTAssertEqual(dst.folders[0].customShortcut, hotkey)
        XCTAssertFalse(dst.folders[0].snippets[0].isEnabled)

        // Error messages describe what is wrong.
        XCTAssertThrowsError(try dst.importArchiveData(Data(#"{"format":"edgetouch.snippets","version":2,"folders":[]}"#.utf8))) { err in
            XCTAssertTrue(err.localizedDescription.contains("version 2"))
        }
        XCTAssertThrowsError(try dst.importArchiveData(Data(#"{"format":"edgetouch.snippets","version":1}"#.utf8))) { err in
            XCTAssertTrue(err.localizedDescription.contains("missing \"folders\""))
        }
    }

    func testClipyUserShapeImportMergeAndRoundTrip() throws {
        let nbsp = "\u{00A0}"
        let xml = """
        <?xml version="1.0" encoding="utf-8" standalone="no"?>
        <folders>
            <folder>
                <title>PROMPTS </title>
                <snippets>
                    <snippet>
                        <title>MAKE IT INTO A PDF </title>
                        <content>GENERATE A PDF WITH THIS CONTENT</content>
                    </snippet>
                </snippets>
            </folder>
            <folder>
                <title>CMD</title>
                <snippets>
                    <snippet>
                        <title>CLEAR CACHE</title>
                        <content>rm -rf ~/Library/Caches/*</content>
                    </snippet>
                </snippets>
            </folder>
            <folder>
                <title>GIT </title>
                <snippets>
                    <snippet><title>STATUS</title><content>git status</content></snippet>
                    <snippet><title>PULL</title><content>git pull --rebase</content></snippet>
                    <snippet><title>DIFF</title><content>git diff&#10;--stat</content></snippet>
                    <snippet><title>LOG</title><content>git log -n 10 --oneline</content></snippet>
                </snippets>
            </folder>
            <folder>
                <title>STUDY</title>
                <snippets>
                    <snippet><title>SUMMARIZE</title><content>Summarize:\(nbsp)key ideas</content></snippet>
                    <snippet><title>SOL SIMPLE</title><content>Solve simply&#10;step by step</content></snippet>
                    <snippet><title>SIMPLIFY</title><content>Explain like I am 12</content></snippet>
                    <snippet><title>QUIZ</title><content>Quiz me with 5 questions</content></snippet>
                    <snippet><title>ANALOGY</title><content>Give an analogy</content></snippet>
                    <snippet><title>MISTAKE PREVENTION</title><content>List common mistakes</content></snippet>
                    <snippet><title>SBS SOL</title><content>Step-by-step solution</content></snippet>
                    <snippet><title>PLAIN</title><content>Rewrite plainly</content></snippet>
                </snippets>
            </folder>
        </folders>
        """

        let dir = tempDirectory()
        let store = SnippetCommandStore(directory: dir)
        let firstReport = try store.importAuto(data: Data(xml.utf8), fileExtension: "xml")
        XCTAssertEqual(firstReport.foldersInFile, 4)
        XCTAssertEqual(firstReport.snippetsAdded, 14)
        XCTAssertEqual(firstReport.snippetsSkipped, 0)
        XCTAssertEqual(firstReport.summary, "Imported 14 snippets in 4 folders (0 skipped)")
        XCTAssertEqual(store.folders.map(\.title), ["PROMPTS", "CMD", "GIT", "STUDY"])
        XCTAssertEqual(store.folders[0].snippets[0].title, "MAKE IT INTO A PDF")
        XCTAssertTrue(store.folders[2].snippets[2].body.contains("\n"))
        XCTAssertEqual(store.folders[3].snippets[0].body, "Summarize:\(nbsp)key ideas")

        // Re-importing the exact same XML skips all 14 duplicates and preserves existing flags.
        store.setFolderEnabled(store.folders[1].id, false)
        let secondReport = try store.importAuto(data: Data(xml.utf8), fileExtension: "xml")
        XCTAssertEqual(secondReport.snippetsAdded, 0)
        XCTAssertEqual(secondReport.snippetsSkipped, 14)
        XCTAssertFalse(store.folders[1].isEnabled)

        // Export to Clipy XML and round-trip into a clean store.
        let exported = store.exportClipyXMLData()
        let clean = SnippetCommandStore(directory: tempDirectory())
        let rtReport = try clean.importAuto(data: exported, fileExtension: "xml")
        XCTAssertEqual(rtReport.foldersInFile, 4)
        XCTAssertEqual(rtReport.snippetsAdded, 14)
        XCTAssertEqual(clean.folders[2].snippets[2].body, "git diff\n--stat")
        XCTAssertEqual(clean.folders[3].snippets[0].body, "Summarize:\(nbsp)key ideas")
    }

    func testHotkeyBackendRouting() {
        let optShiftP = HotkeySpec(keyCode: 35, modifiers: HotkeySpec.option | HotkeySpec.shift, keyLabel: "P")
        let optShiftC = HotkeySpec(keyCode: 8, modifiers: HotkeySpec.option | HotkeySpec.shift, keyLabel: "C")
        let optOnly = HotkeySpec(keyCode: 8, modifiers: HotkeySpec.option, keyLabel: "C")
        let cmdShiftV = HotkeySpec(keyCode: 9, modifiers: HotkeySpec.command | HotkeySpec.shift, keyLabel: "V")
        let ctrlOptP = HotkeySpec(keyCode: 35, modifiers: HotkeySpec.control | HotkeySpec.option, keyLabel: "P")

        XCTAssertEqual(HotkeyRouter.preferredBackend(for: optShiftP), .eventTap)
        XCTAssertEqual(HotkeyRouter.preferredBackend(for: optShiftC), .eventTap)
        XCTAssertEqual(HotkeyRouter.preferredBackend(for: optOnly), .eventTap)
        XCTAssertEqual(HotkeyRouter.preferredBackend(for: cmdShiftV), .carbon)
        XCTAssertEqual(HotkeyRouter.preferredBackend(for: ctrlOptP), .carbon)
    }

    func testFingerModeOneTimeMigration() throws {
        // Legacy config without configVersion resets "two" -> "either".
        let legacyJSON = #"{"fingerMode":"two","showHUD":true}"#
        let migrated = try JSONDecoder().decode(AppConfig.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(migrated.configVersion, AppConfig.currentVersion)
        XCTAssertEqual(migrated.fingerMode, .either)

        // Current v2 config keeps user's explicit choice of "two".
        let currentJSON = #"{"configVersion":2,"fingerMode":"two"}"#
        let preserved = try JSONDecoder().decode(AppConfig.self, from: Data(currentJSON.utf8))
        XCTAssertEqual(preserved.configVersion, 2)
        XCTAssertEqual(preserved.fingerMode, .two)
    }
}
