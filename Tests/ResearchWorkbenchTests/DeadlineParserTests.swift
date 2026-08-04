import AppKit
import SwiftUI
import XCTest
@testable import ResearchWorkbench

final class DeadlineParserTests: XCTestCase {
    @MainActor
    func testMigratesOnlyLegacyBrandedStarterProject() throws {
        var data = WorkbenchData(
            projects: [
                ResearchProject(
                    title: "KAI Lab 科研工作台",
                    summary: "从设置开始配置服务器、仓库、Outlook 与研究日程。",
                    stage: .active,
                    progress: 0.15,
                    tasks: [
                        ResearchTask(title: "配置第一台服务器", priority: .high),
                        ResearchTask(title: "添加论文仓库", priority: .medium),
                        ResearchTask(title: "连接 Outlook 论文邮件", priority: .medium)
                    ]
                ),
                ResearchProject(title: "KAI Lab 科研工作台", stage: .active, progress: 0.6)
            ]
        )
        data.settings.language = .simplifiedChinese

        XCTAssertTrue(AppModel.migrateLegacyGenericDefaults(in: &data))
        XCTAssertEqual(data.projects[0].title, "Research Workbench")
        XCTAssertEqual(data.projects[0].summary, "从设置开始配置团队名称、服务器、仓库、Outlook 与研究日程。")
        XCTAssertEqual(data.projects[1].title, "KAI Lab 科研工作台")
        XCTAssertFalse(AppModel.migrateLegacyGenericDefaults(in: &data))
    }

    func testParsesFlattenedCCFYAML() throws {
        let yaml = """
        - title: TESTCONF
          description: Test Conference
          sub: AI
          rank:
            ccf: A
          confs:
          - year: 2030
            id: test30
            link: https://example.com
            timeline:
            - abstract_deadline: '2029-08-01 23:59:59'
              deadline: '2029-08-08 23:59:59'
            timezone: UTC-12
            place: Hong Kong
        """
        let result = DeadlineYAMLParser.parse(yaml)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result.first?.title, "TESTCONF")
        XCTAssertEqual(result.first?.rank, "A")
        XCTAssertEqual(result.last?.deadlineLabel, "投稿")
    }

    func testParsesCurrentCCFDatasetWhenCached() throws {
        let cache = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/ResearchWorkbench/ccf-allconf.yml")
        guard let yaml = try? String(contentsOf: cache, encoding: .utf8) else { return }
        let result = DeadlineYAMLParser.parse(yaml)
        XCTAssertGreaterThan(result.count, 300)
        XCTAssertTrue(result.contains { $0.title == "AAAI" && $0.rank == "A" })
    }

    @MainActor
    func testDashboardRenders() throws {
        let view = RootView()
            .environmentObject(AppModel.shared)
            .frame(width: 1_180, height: 760)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let image = renderer.cgImage else {
            XCTFail("Dashboard did not render")
            return
        }
        XCTAssertEqual(image.width, 1_180)
        XCTAssertEqual(image.height, 760)
        if let path = ProcessInfo.processInfo.environment["RESEARCH_WORKBENCH_SNAPSHOT"] {
            let representation = NSBitmapImageRep(cgImage: image)
            try representation.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }

    @MainActor
    func testClosedWorkbenchWindowCanBeShownAgain() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_180, height: 760),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Research Workbench"
        window.isReleasedWhenClosed = false
        window.orderFront(nil)
        window.close()
        XCTAssertFalse(window.isVisible)

        DesktopWindowController.show(activate: false)
        XCTAssertTrue(window.isVisible)
        XCTAssertFalse(window.isMiniaturized)

        window.close()
    }

    @MainActor
    func testDockReopenRestoresDesktopWindowForEditing() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_180, height: 760),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Research Workbench"
        window.isReleasedWhenClosed = false

        let model = AppModel.shared
        let previousDesktopLevel = model.data.settings.desktopLevel
        let previousLock = model.isInteractionLocked
        defer {
            model.data.settings.desktopLevel = previousDesktopLevel
            model.isInteractionLocked = previousLock
            window.close()
        }

        model.data.settings.desktopLevel = true
        model.isInteractionLocked = true
        DesktopWindowController.apply(model: model, locked: true)
        XCTAssertFalse(window.isMovable)
        XCTAssertFalse(window.styleMask.contains(.resizable))
        XCTAssertNotEqual(window.level, .normal)

        let handled = AppDelegate().applicationShouldHandleReopen(NSApp, hasVisibleWindows: true)
        XCTAssertTrue(handled)
        XCTAssertFalse(model.data.settings.desktopLevel)
        XCTAssertFalse(model.isInteractionLocked)
        XCTAssertEqual(window.level, .normal)
        XCTAssertTrue(window.isMovable)
        XCTAssertTrue(window.isMovableByWindowBackground)
        XCTAssertTrue(window.styleMask.contains(.resizable))
    }
}
