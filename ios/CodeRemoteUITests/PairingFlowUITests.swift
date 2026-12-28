import XCTest

/// End-to-end simulator flows. Requires a running host (`coderemote start --tunnel none --port 0 <dir>`)
/// whose pairing string is provided via CR_PAIRING_STRING (or TEST_RUNNER_CR_PAIRING_STRING) or the file
/// /tmp/coderemote-e2e-pairing.txt. The app auto-pairs on first launch when no machine is saved.
final class PairingFlowUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func pairingString() -> String {
        let env = ProcessInfo.processInfo.environment
        for key in ["CR_PAIRING_STRING", "TEST_RUNNER_CR_PAIRING_STRING"] {
            if let value = env[key], !value.isEmpty { return value }
        }
        if let text = try? String(contentsOfFile: "/tmp/coderemote-e2e-pairing.txt", encoding: .utf8) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return ""
    }

    private func dismissKeyboardIntroIfNeeded(_ app: XCUIApplication) {
        let continueButton = app.buttons["Continue"]
        if continueButton.waitForExistence(timeout: 1.5) {
            continueButton.tap()
        }
    }

    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        // XCUIScreen captures the full screen including the system keyboard window.
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launchPaired() throws -> XCUIApplication {
        let pairing = pairingString()
        guard !pairing.isEmpty else {
            throw XCTSkip("No pairing string provided; set CR_PAIRING_STRING to run simulator E2E flows.")
        }
        let app = XCUIApplication()
        app.launchEnvironment["CR_PAIRING_STRING"] = pairing
        app.launch()
        let activeHeader = app.staticTexts["活跃 Claude 会话"]
        XCTAssertTrue(activeHeader.waitForExistence(timeout: 25), "session list should appear after pairing")
        return app
    }

    private func tapBack(_ app: XCUIApplication) {
        let back = app.navigationBars.buttons.matching(NSPredicate(format: "identifier == 'BackButton'")).firstMatch
        if back.waitForExistence(timeout: 4) {
            back.tap()
        } else {
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
    }

    func test01_TerminalAndStandardKeyboard() throws {
        let app = try launchPaired()
        attachScreenshot(app, name: "01-session-list")

        // History collapses behind its section header by default; the header row is the disclosure control.
        let historyHeader = app.descendants(matching: .any)["sessionHistoryWindowHeader"]
        for _ in 0..<3 where !historyHeader.exists {
            app.swipeUp()
        }
        XCTAssertTrue(historyHeader.waitForExistence(timeout: 5), "history section should expose the 7-day window header")
        let collapsibleHeader = app.buttons["sessionHistoryWindowHeader"]
        XCTAssertTrue(collapsibleHeader.waitForExistence(timeout: 5), "collapsible history header should be a button")
        XCTAssertTrue(
            collapsibleHeader.label.contains("历史会话，最近 7 天，共"),
            "history header accessibility label should expose window and count"
        )
        XCTAssertTrue(collapsibleHeader.label.contains("已收起"), "collapsed history header should expose state")
        XCTAssertFalse(app.buttons["toggleAllHistoryButton"].exists, "old bottom expand toggle should be removed")
        XCTAssertFalse(app.buttons["historyClaudeRow-0"].exists, "collapsed history must render 0 rows")
        XCTAssertFalse(app.buttons["historyClaudeRow-2"].exists, "collapsed history must not pre-render 3 rows")
        XCTAssertFalse(app.buttons["loadOlderHistoryButton"].exists, "查看更早 should be hidden while collapsed")

        // Tap the header row to expand the full 7-day window.
        collapsibleHeader.tap()
        XCTAssertTrue(app.buttons["historyClaudeRow-0"].waitForExistence(timeout: 5), "expanding reveals newest history row")
        XCTAssertTrue(app.buttons["historyClaudeRow-3"].waitForExistence(timeout: 5), "expanding reveals rows past 3")
        XCTAssertTrue(collapsibleHeader.label.contains("已展开"), "expanded history header should expose state")
        attachScreenshot(app, name: "22-session-history-expanded")

        // Scroll into the expanded rows; the sticky header remains tappable and collapses the whole section.
        app.swipeUp()
        app.swipeUp()
        XCTAssertTrue(collapsibleHeader.exists, "sticky history header should stay visible while scrolled")
        collapsibleHeader.tap()
        XCTAssertTrue(collapsibleHeader.label.contains("已收起"), "collapsed history header should expose state again")

        // "历史" filter shows the full window directly with a static header.
        let historyFilter = app.buttons["sessionFilter-history"]
        for _ in 0..<4 where !historyFilter.exists {
            app.swipeDown()
        }
        XCTAssertTrue(historyFilter.waitForExistence(timeout: 5), "history filter pill should exist")
        historyFilter.tap()
        XCTAssertTrue(app.buttons["historyClaudeRow-0"].waitForExistence(timeout: 5), "history filter should show full window")
        XCTAssertTrue(app.buttons["historyClaudeRow-3"].waitForExistence(timeout: 5), "history filter should show rows past 3")
        let filteredHeader = app.descendants(matching: .any)["sessionHistoryWindowHeader"]
        XCTAssertTrue(filteredHeader.waitForExistence(timeout: 5))
        XCTAssertTrue(filteredHeader.label.contains("历史会话，最近 7 天，共"), "filtered header keeps window label")
        XCTAssertFalse(app.buttons["sessionHistoryWindowHeader"].exists, "history filter header should be static")
        attachScreenshot(app, name: "23-session-history-filter-full")

        // Returning to 全部 restores the collapsed disclosure header.
        let allFilter = app.buttons["sessionFilter-all"]
        for _ in 0..<4 where !allFilter.exists {
            app.swipeDown()
        }
        allFilter.tap()
        XCTAssertTrue(app.buttons["sessionHistoryWindowHeader"].waitForExistence(timeout: 5), "back to 全部 returns collapsible header")
        XCTAssertFalse(app.buttons["historyClaudeRow-0"].exists, "back to 全部 restores collapsed state")

        // Switch to the Terminals tab
        let terminalsTab = app.buttons["tabBar-terminals"]
        XCTAssertTrue(terminalsTab.waitForExistence(timeout: 5), "floating tab bar should exist")
        terminalsTab.tap()

        let addTerminal = app.buttons["addTerminalButton"]
        XCTAssertTrue(addTerminal.waitForExistence(timeout: 8), "terminal manager should open")
        addTerminal.tap()
        let createTerminal = app.buttons["createTerminalButton"]
        XCTAssertTrue(createTerminal.waitForExistence(timeout: 10))
        createTerminal.tap()

        XCTAssertTrue(app.buttons["key-esc"].waitForExistence(timeout: 15), "terminal view should open")
        let webView = app.webViews.firstMatch
        XCTAssertTrue(webView.waitForExistence(timeout: 10), "terminal web view should exist")

        // Wait for the shell prompt to be rendered by xterm (accessibility tree)
        let prompt = webView.staticTexts.containing(NSPredicate(format: "label CONTAINS 'cr-ui-workspace'")).firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 15), "shell prompt should be rendered by xterm")
        attachScreenshot(app, name: "02-terminal")

        // Explicit "pop keyboard up" button is always available when the keyboard is hidden
        let showKeyboard = app.buttons["showKeyboardButton"]
        XCTAssertTrue(showKeyboard.waitForExistence(timeout: 5), "an explicit show-keyboard button should be visible")

        // Tap the terminal -> native bridge focuses the hidden text field -> standard iOS keyboard appears
        webView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
        let keyboard = app.keyboards.firstMatch
        let keyboardAppeared = keyboard.waitForExistence(timeout: 8)
        dismissKeyboardIntroIfNeeded(app)
        XCTAssertTrue(keyboardAppeared, "tapping the terminal should bring up the standard iOS keyboard")

        // Standard keyboard exposes the number/letter switch key (label varies by keyboard layout:
        // e.g. "Number-Plane" for the Chinese 9-key keyboard, "123" / "more" for QWERTY layouts).
        let hasNumberSwitch = keyboard.keys["Number-Plane"].exists
            || keyboard.keys["123"].exists
            || keyboard.keys["more"].exists
            || keyboard.keys["numbers"].exists
            || app.keys["123"].exists
            || app.buttons["123"].exists
        XCTAssertTrue(hasNumberSwitch, "standard keyboard should expose the 123/ABC switch key")
        XCTAssertTrue(keyboard.keys.count >= 10, "standard keyboard should expose alpha/number keys")
        attachScreenshot(app, name: "03-terminal-keyboard")

        // Type a command through the system keyboard; output is rendered in the terminal
        app.typeText("echo UI_KBD_OK\n")
        let output = webView.staticTexts.containing(NSPredicate(format: "label CONTAINS 'UI_KBD_OK'")).firstMatch
        XCTAssertTrue(output.waitForExistence(timeout: 10), "typed command output should render in the terminal")
        attachScreenshot(app, name: "04-terminal-echo")

        // Extra shortcuts panel: Shift+Tab (Claude Code mode switch) and common Ctrl shortcuts
        let extraToggle = app.buttons["extraKeysToggleButton"]
        XCTAssertTrue(extraToggle.waitForExistence(timeout: 3), "extra keys toggle should exist")
        extraToggle.tap()
        XCTAssertTrue(app.buttons["key-shiftTab"].waitForExistence(timeout: 5), "extra shortcuts panel should open")
        XCTAssertTrue(app.buttons["key-ctrlC"].exists, "extra panel should expose Ctrl+C")
        XCTAssertTrue(app.buttons["key-ctrlL"].exists, "extra panel should expose Ctrl+L")
        attachScreenshot(app, name: "14-terminal-shortcuts")
        extraToggle.tap()

        // Shift+Tab sends ESC [ Z (CSI Z); verify with `cat -v` which prints control chars visibly
        app.typeText("cat -v\n")
        let shiftTabKey = app.buttons["key-⇧tab"]
        XCTAssertTrue(shiftTabKey.waitForExistence(timeout: 3), "Shift+Tab key should exist in the shortcut bar")
        shiftTabKey.tap()
        let shiftTabOutput = webView.staticTexts.containing(NSPredicate(format: "label CONTAINS '^[[Z'")).firstMatch
        XCTAssertTrue(shiftTabOutput.waitForExistence(timeout: 8), "Shift+Tab should deliver ESC [ Z to the PTY")

        // Sticky Ctrl: arm Ctrl, then type "d" -> Ctrl+D (EOT) ends `cat`
        let ctrlToggle = app.buttons["ctrlToggleButton"]
        XCTAssertTrue(ctrlToggle.waitForExistence(timeout: 3), "sticky Ctrl toggle should exist")
        ctrlToggle.tap()
        XCTAssertTrue(app.buttons["cancelCtrlButton"].waitForExistence(timeout: 3), "Ctrl armed banner should appear")
        attachScreenshot(app, name: "15-terminal-ctrl-armed")
        app.typeText("d")
        let ctrlDonePrompt = webView.staticTexts.containing(NSPredicate(format: "label CONTAINS 'cr-ui-workspace'")).firstMatch
        XCTAssertTrue(ctrlDonePrompt.waitForExistence(timeout: 5))
        app.typeText("echo CTRL_DONE\n")
        let ctrlDone = webView.staticTexts.containing(NSPredicate(format: "label CONTAINS 'CTRL_DONE'")).firstMatch
        XCTAssertTrue(ctrlDone.waitForExistence(timeout: 10), "sticky Ctrl+D should end cat and return to the shell")

        // Hide keyboard, then bring it back with the explicit show-keyboard button
        let dismissKeyboard = app.buttons["dismissKeyboardButton"]
        if dismissKeyboard.waitForExistence(timeout: 3) {
            dismissKeyboard.tap()
        }
        let showAgain = app.buttons["showKeyboardButton"]
        XCTAssertTrue(showAgain.waitForExistence(timeout: 5), "show-keyboard button should reappear after hiding the keyboard")
        showAgain.tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 8), "tapping the show-keyboard button should pop the keyboard back up")
    }

    func test02_NewClaudeSessionKeyboardAndReply() throws {
        let app = try launchPaired()

        let addButton = app.buttons["addSessionButton"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 5))
        addButton.tap()

        let promptField = app.textViews["promptField"]
        XCTAssertTrue(promptField.waitForExistence(timeout: 10))
        promptField.tap()
        let keyboard = app.keyboards.firstMatch
        let keyboardAppeared = keyboard.waitForExistence(timeout: 6)
        dismissKeyboardIntroIfNeeded(app)
        XCTAssertTrue(keyboardAppeared, "tapping the prompt field should bring up the standard keyboard")

        promptField.typeText("Reply with exactly: PONG-OK. Do not use any tools.")
        attachScreenshot(app, name: "05-new-claude-session")

        let doneButton = app.buttons["keyboardDoneButton"]
        if doneButton.waitForExistence(timeout: 2) {
            doneButton.tap()
        }
        app.buttons["createClaudeButton"].tap()

        let inputField = app.textFields["chatInputField"]
        XCTAssertTrue(inputField.waitForExistence(timeout: 15), "chat view should open")

        let reply = app.staticTexts["PONG-OK"]
        XCTAssertTrue(reply.waitForExistence(timeout: 90), "assistant reply should stream back")
        let sentPrompt = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Reply with exactly'")).firstMatch
        XCTAssertTrue(sentPrompt.exists, "the initial user prompt should be visible in the chat")
        XCTAssertFalse(app.buttons["jumpToLatestButton"].exists, "short conversations should not show jump-to-latest")
        XCTAssertFalse(app.descendants(matching: .any)["resultMarker"].exists, "success result marker should stay hidden")
        XCTAssertFalse(app.staticTexts["工具结果"].exists, "raw tool result rows should not appear in chat prose")
        attachScreenshot(app, name: "06-chat-reply")
    }

    func test03_PermissionApproval() throws {
        let app = try launchPaired()

        app.buttons["addSessionButton"].tap()
        let promptField = app.textViews["promptField"]
        XCTAssertTrue(promptField.waitForExistence(timeout: 10))
        promptField.tap()
        dismissKeyboardIntroIfNeeded(app)
        promptField.typeText("Use the Write tool to create a file named ui-approve.txt in the current directory with content ok. Do not use Bash. Then reply with exactly APPROVED-DONE.")
        app.buttons["createClaudeButton"].tap()

        XCTAssertTrue(app.textFields["chatInputField"].waitForExistence(timeout: 15), "chat view should open")
        let allowButton = app.buttons["allowPermissionButton"]
        XCTAssertTrue(allowButton.waitForExistence(timeout: 90), "permission request card should appear")
        attachScreenshot(app, name: "07-permission-request")
        allowButton.tap()

        let done = app.staticTexts["APPROVED-DONE"]
        XCTAssertTrue(done.waitForExistence(timeout: 90), "final reply after approval")
        XCTAssertFalse(app.descendants(matching: .any)["toolUseCard"].exists, "raw tool cards should stay hidden")
        XCTAssertFalse(app.descendants(matching: .any)["toolResultCard"].exists, "raw tool results should stay hidden")
        XCTAssertFalse(app.descendants(matching: .any)["resultMarker"].exists, "success result marker should stay hidden")
        XCTAssertFalse(app.staticTexts["工具结果"].exists, "raw tool result rows should stay hidden")
        XCTAssertFalse(app.staticTexts["工具结果（失败）"].exists, "raw failed tool rows should stay hidden")
        XCTAssertTrue(app.staticTexts["Claude"].exists, "assistant turn should still render its prose")
        attachScreenshot(app, name: "08-permission-approved")
    }

    func test04_TerminalHistoryManagement() throws {
        let app = try launchPaired()

        let terminalsTab = app.buttons["tabBar-terminals"]
        XCTAssertTrue(terminalsTab.waitForExistence(timeout: 5))
        terminalsTab.tap()
        XCTAssertTrue(app.buttons["addTerminalButton"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["电脑上的活跃 Claude 会话"].exists, "terminal tab should not duplicate PC Claude sessions")
        XCTAssertFalse(app.buttons["toggleActiveClaudeSection"].exists, "terminal tab should not expose the old active Claude section")

        // Create a terminal using the host directory browser and pick a new path
        app.buttons["addTerminalButton"].tap()
        let browse = app.buttons["browseDirectoryButton"]
        XCTAssertTrue(browse.waitForExistence(timeout: 10), "workspace picker should show browse action")
        browse.tap()
        let chooseDirectory = app.buttons["chooseDirectoryButton"]
        XCTAssertTrue(chooseDirectory.waitForExistence(timeout: 10), "directory browser should open")
        let parentButton = app.buttons["directoryParentButton"]
        if parentButton.waitForExistence(timeout: 5) {
            parentButton.tap()
            sleep(1)
        }
        attachScreenshot(app, name: "16-terminal-directory-picker")
        chooseDirectory.tap()

        let createTerminal = app.buttons["createTerminalButton"]
        XCTAssertTrue(createTerminal.waitForExistence(timeout: 10))
        createTerminal.tap()
        XCTAssertTrue(app.buttons["key-esc"].waitForExistence(timeout: 15), "terminal view should open")

        // Rename the live terminal from the "…" menu
        app.buttons["terminalMenuButton"].tap()
        let renameItem = app.buttons["renameTerminalMenuItem"]
        XCTAssertTrue(renameItem.waitForExistence(timeout: 5), "rename menu item should exist")
        renameItem.tap()
        let renameAlert = app.alerts["重命名终端"]
        XCTAssertTrue(renameAlert.waitForExistence(timeout: 5), "rename alert should appear")
        let renameField = renameAlert.textFields.firstMatch
        XCTAssertTrue(renameField.waitForExistence(timeout: 3))
        renameField.tap()
        if let existing = renameField.value as? String, !existing.isEmpty {
            renameField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count + 1))
        }
        renameField.typeText("my-term")
        // Let the keyboard transition settle before tapping the alert's save button.
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 2)
        Thread.sleep(forTimeInterval: 0.5)
        renameAlert.buttons["保存"].tap()
        XCTAssertTrue(app.navigationBars["my-term"].waitForExistence(timeout: 10), "terminal title should update after rename")
        attachScreenshot(app, name: "17-terminal-renamed")

        // End the terminal via the "…" menu
        app.buttons["terminalMenuButton"].tap()
        let killButton = app.buttons["killTerminalButton"]
        XCTAssertTrue(killButton.waitForExistence(timeout: 5))
        killButton.tap()

        // Back on the terminal manager: closed terminal appears in history with reopen action
        let reopenButton = app.buttons["reopenHistoryButton-0"]
        XCTAssertTrue(reopenButton.waitForExistence(timeout: 12), "closed terminal should appear in terminal history")
        attachScreenshot(app, name: "09-terminal-history")

        // Reopen from history -> a new live terminal opens in the same directory
        reopenButton.tap()
        XCTAssertTrue(app.buttons["key-esc"].waitForExistence(timeout: 15), "reopened terminal should open")

        // Back to the terminal list: running terminal row should exist
        tapBack(app)
        let liveRow = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'terminalRow-'")).firstMatch
        XCTAssertTrue(liveRow.waitForExistence(timeout: 10), "reopened terminal should be listed as running")
        XCTAssertTrue(liveRow.label.contains("普通终端"), "plain shell terminal row should carry the 普通终端 badge")
        attachScreenshot(app, name: "10-terminal-manager")

        let reopenNote = app.staticTexts["terminalHistoryReopenNote"]
        for _ in 0..<3 where !reopenNote.exists {
            app.swipeUp()
        }
        XCTAssertTrue(reopenNote.waitForExistence(timeout: 5), "terminal history should explain reopen starts a new shell")
        XCTAssertTrue(reopenNote.label.contains("新的普通 Shell"), "reopen note should mention 新的普通 Shell")

        // The UI test host injects one deterministic external active Claude session, so the
        // cross-tab guidance must be present and tappable.
        let goToSessions = app.buttons["terminalGoToSessionsButton"]
        for _ in 0..<6 where !goToSessions.exists {
            app.swipeUp()
        }
        XCTAssertTrue(goToSessions.waitForExistence(timeout: 5), "external active session should surface cross-tab guidance")
        goToSessions.tap()
        XCTAssertTrue(
            app.staticTexts["活跃 Claude 会话"].waitForExistence(timeout: 8),
            "cross-tab guidance should switch back to the sessions tab"
        )
        let externalRow = app.buttons["activeClaudeRow-11111111-2222-4333-8444-555555555555"]
        for _ in 0..<3 where !externalRow.exists {
            app.swipeDown()
        }
        XCTAssertTrue(externalRow.waitForExistence(timeout: 8), "sessions tab should list the external active Claude session")
        XCTAssertFalse(
            app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'openSessionTerminalButton-'")).firstMatch.exists,
            "session rows should not duplicate the terminal takeover button"
        )
    }

    func test05_Settings() throws {
        let app = try launchPaired()

        let settingsTab = app.buttons["tabBar-settings"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 5))
        settingsTab.tap()

        let addMachine = app.buttons["settingsAddMachineRow"]
        XCTAssertTrue(addMachine.waitForExistence(timeout: 8), "settings page should show connection section")
        let keyboardRow = app.buttons["settingsKeyboardRow"]
        let terminalHistoryRow = app.buttons["settingsTerminalHistoryRow"]
        if !terminalHistoryRow.exists {
            app.swipeUp()
        }
        XCTAssertTrue(terminalHistoryRow.waitForExistence(timeout: 5), "terminal history entry should exist in settings")
        XCTAssertTrue(keyboardRow.exists, "keyboard entry should exist in settings")
        attachScreenshot(app, name: "11-settings")

        terminalHistoryRow.tap()
        XCTAssertTrue(app.navigationBars["终端"].waitForExistence(timeout: 8), "settings should navigate to terminal manager")
        attachScreenshot(app, name: "12-settings-terminal-history")
        tapBack(app)

        app.swipeUp()
        let permissionRow = app.buttons["settingsPermissionRow"]
        XCTAssertTrue(permissionRow.waitForExistence(timeout: 5), "default permission mode entry should exist")
        attachScreenshot(app, name: "13-settings-more")
    }

    private func dragTerminal(_ webView: XCUIElement, from startY: CGFloat, to endY: CGFloat) {
        let start = webView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: startY))
        let end = webView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: endY))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    @discardableResult
    private func hideKeyboard(_ app: XCUIApplication) -> Bool {
        let keyboard = app.keyboards.firstMatch
        guard keyboard.exists else { return true }
        let dismiss = app.buttons["dismissKeyboardButton"]
        for _ in 0..<2 {
            if dismiss.waitForExistence(timeout: 2) {
                Thread.sleep(forTimeInterval: 0.35)
                dismiss.tap()
            }
            if keyboard.waitForNonExistence(timeout: 4) { return true }
        }
        return false
    }

    private func waitForHistoryHUD(_ app: XCUIApplication, labelContains text: String, timeout: TimeInterval = 2) -> Bool {
        let element = app.staticTexts.matching(
            NSPredicate(format: "identifier == 'terminalHistoryHUD' AND label CONTAINS %@", text)
        ).firstMatch
        return element.waitForExistence(timeout: timeout)
    }

    private func openFreshTerminal(_ app: XCUIApplication) throws -> XCUIElement {
        let terminalsTab = app.buttons["tabBar-terminals"]
        XCTAssertTrue(terminalsTab.waitForExistence(timeout: 5), "floating tab bar should exist")
        terminalsTab.tap()

        let addTerminal = app.buttons["addTerminalButton"]
        XCTAssertTrue(addTerminal.waitForExistence(timeout: 8), "terminal manager should open")
        addTerminal.tap()
        let createTerminal = app.buttons["createTerminalButton"]
        XCTAssertTrue(createTerminal.waitForExistence(timeout: 10))
        createTerminal.tap()

        XCTAssertTrue(app.buttons["key-esc"].waitForExistence(timeout: 15), "terminal view should open")
        let webView = app.webViews.firstMatch
        XCTAssertTrue(webView.waitForExistence(timeout: 10), "terminal web view should exist")
        let prompt = webView.staticTexts.containing(NSPredicate(format: "label CONTAINS 'cr-ui-workspace'")).firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 15), "shell prompt should be rendered by xterm")
        return webView
    }

    func test06_TerminalSwipeScroll() throws {
        let app = try launchPaired()
        let webView = try openFreshTerminal(app)
        let keyboard = app.keyboards.firstMatch
        let backToLatest = app.buttons["terminalBackToLatestButton"]

        // Fresh short shell has no history: dragging down hits the boundary without a pill or keyboard.
        dragTerminal(webView, from: 0.3, to: 0.7)
        XCTAssertTrue(
            waitForHistoryHUD(app, labelContains: "没有更早的历史内容"),
            "no-history drag should show the no-history HUD"
        )
        XCTAssertFalse(backToLatest.exists, "no-history drag must not show back-to-latest")
        XCTAssertFalse(keyboard.exists, "no-history drag must not open the keyboard")

        // Tapping the terminal still focuses the native keyboard (tap vs drag split).
        webView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 8), "tapping terminal should still open the keyboard")
        dismissKeyboardIntroIfNeeded(app)

        // Generate normal scrollback output with a marker absent from the echoed command line.
        app.typeText("seq 100 220 | sed 's/^/ROW /'\n")
        let lastLine = webView.staticTexts.containing(NSPredicate(format: "label CONTAINS 'ROW 220'")).firstMatch
        XCTAssertTrue(lastLine.waitForExistence(timeout: 10), "seq output should render")
        XCTAssertTrue(hideKeyboard(app), "keyboard should hide")
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 3), "keyboard should hide")
        XCTAssertFalse(backToLatest.exists, "back-to-latest should be hidden at the bottom")

        // Finger drag down pulls earlier history into view without summoning the keyboard.
        dragTerminal(webView, from: 0.3, to: 0.75)
        // The HUD is transient (1.4s after scrolling stops), so assert it before slower queries.
        XCTAssertTrue(
            waitForHistoryHUD(app, labelContains: "距离最新"),
            "history HUD should show distance from latest while browsing"
        )
        attachScreenshot(app, name: "18-terminal-swipe-history")
        XCTAssertTrue(backToLatest.waitForExistence(timeout: 5), "browsing shell history should show back-to-latest")
        XCTAssertFalse(keyboard.exists, "dragging history must not open the keyboard")

        // One tap returns to the latest output.
        backToLatest.tap()
        XCTAssertTrue(backToLatest.waitForNonExistence(timeout: 5), "back-to-latest should hide after returning")
        XCTAssertTrue(lastLine.waitForExistence(timeout: 5), "latest output should be visible again")
        attachScreenshot(app, name: "19-terminal-back-to-latest")

        // PgUp/PgDn remain in the "更多" panel alongside the updated swipe hint.
        app.buttons["extraKeysToggleButton"].tap()
        XCTAssertTrue(app.buttons["key-PgUp"].waitForExistence(timeout: 5), "PgUp should remain in extra keys")
        XCTAssertTrue(app.buttons["key-PgDn"].exists, "PgDn should remain in extra keys")
        XCTAssertTrue(
            app.staticTexts.containing(NSPredicate(format: "label CONTAINS '终端区上下滑动'")).firstMatch.exists,
            "extra keys panel should mention swipe scrolling"
        )
        app.buttons["extraKeysToggleButton"].tap()

        // With the keyboard open, dragging still browses history and keeps the keyboard.
        webView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 8), "keyboard should open after tap")
        dragTerminal(webView, from: 0.2, to: 0.7)
        XCTAssertTrue(backToLatest.waitForExistence(timeout: 5), "dragging with keyboard up should show back-to-latest")
        XCTAssertTrue(keyboard.exists, "dragging with the keyboard up must not dismiss it")
        attachScreenshot(app, name: "21-terminal-swipe-with-keyboard")
        XCTAssertTrue(hideKeyboard(app), "keyboard should hide")
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 3), "keyboard should hide")
        if backToLatest.exists {
            backToLatest.tap()
            XCTAssertTrue(backToLatest.waitForNonExistence(timeout: 5))
        }

        // Deterministic TUI fixture: alternate screen + SGR mouse reporting (like Claude Code).
        webView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 8), "keyboard should open to type the fixture command")
        let fixturePath = "/tmp/cr-tui-fixture-\(UUID().uuidString.prefix(8)).js"
        let fixtureScript = #"""
        let page=0,b='',sw=false;const fs=require('fs');function draw(){let s='\x1b[2J\x1b[H';for(let i=0;i<20;i++)s+='PAGE '+page+' LINE '+i+'\r\n';s+=(page?'Jump to bottom (click) \u2193':'Latest TUI_LATEST')+'\r\n';process.stdout.write(s)}
        process.stdin.setRawMode(true);process.stdin.resume();process.stdin.on('data',d=>{b+=d.toString();const re=/\x1b\[<(64|65);\d+;\d+M/g;let m;while((m=re.exec(b))){if(m[1]==='64'){sw=true;page=Math.min(60,page+1);draw()}else{if(sw){sw=false;continue}page=Math.max(0,page-1);draw()}}b=''});process.on('SIGWINCH',draw);process.stdout.write('\x1b[?1049h\x1b[?1000h\x1b[?1006h');draw();setTimeout(()=>{process.stdout.write('\x1b[?1000l\x1b[?1006l\x1b[?1049l');try{fs.unlinkSync(__filename)}catch(e){}process.exit(0)},30000);
        """#
        let b64 = Data(fixtureScript.utf8).base64EncodedString()
        app.typeText("echo '\(b64)' | base64 -D > \(fixturePath) && node \(fixturePath)\n")
        let latestMarker = webView.staticTexts.containing(NSPredicate(format: "label CONTAINS 'TUI_LATEST'")).firstMatch
        XCTAssertTrue(latestMarker.waitForExistence(timeout: 12), "TUI fixture should render its latest page")
        XCTAssertTrue(hideKeyboard(app), "keyboard should hide")
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 3), "keyboard should hide")

        // Dragging in the alternate-screen + mouse-reporting TUI sends SGR wheel up.
        dragTerminal(webView, from: 0.3, to: 0.75)
        XCTAssertTrue(backToLatest.waitForExistence(timeout: 6), "TUI history swipe should show back-to-latest")
        XCTAssertFalse(keyboard.exists, "TUI drag must not open the keyboard")
        let jumpHint = webView.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Jump to bottom'")).firstMatch
        XCTAssertTrue(jumpHint.waitForExistence(timeout: 6), "TUI fixture should render an earlier page after wheel-up")
        attachScreenshot(app, name: "20-terminal-tui-swipe-history")

        // Swiping back toward latest must reach the real bottom even though Claude swallows the
        // first wheel-down after an up burst (the fixture mimics that asymmetry).
        for _ in 0..<5 where !latestMarker.exists {
            dragTerminal(webView, from: 0.8, to: 0.15)
        }
        XCTAssertTrue(latestMarker.waitForExistence(timeout: 6), "swiping toward latest should reach the latest TUI page")
        XCTAssertTrue(backToLatest.waitForNonExistence(timeout: 6), "pill should hide once TUI reaches the bottom")

        // Native back-to-latest sends a wheel-down burst and returns to the latest TUI page.
        dragTerminal(webView, from: 0.3, to: 0.75)
        XCTAssertTrue(backToLatest.waitForExistence(timeout: 6), "second TUI swipe should show back-to-latest")
        backToLatest.tap()
        XCTAssertTrue(backToLatest.waitForNonExistence(timeout: 6), "back-to-latest should hide after TUI return")
        XCTAssertTrue(latestMarker.waitForExistence(timeout: 6), "TUI should return to its latest page")
    }
}
