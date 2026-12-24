import AppKit
import Carbon

struct Answer: Decodable {
    let text: String
    let needs_context: Bool
}

final class PopupPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class DragSurface: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

// Use one glass surface so the desktop, not another opaque view, is sampled.
func surface(_ content: NSView, radius: CGFloat) -> NSView {
    let bounds = content.bounds
    let shell: NSView
    #if compiler(>=6.2)
    if #available(macOS 26.0, *) {
        let glass = NSGlassEffectView(frame: bounds)
        glass.cornerRadius = radius
        glass.contentView = content
        shell = glass
    } else {
        shell = frosted(content)
    }
    #else
    shell = frosted(content)
    #endif
    shell.wantsLayer = true
    shell.layer?.cornerRadius = radius
    shell.layer?.masksToBounds = true
    shell.layer?.borderWidth = 1
    shell.layer?.borderColor = NSColor.white.withAlphaComponent(0.48).cgColor
    return shell
}

func frosted(_ content: NSView) -> NSView {
    let frost = NSVisualEffectView(frame: content.bounds)
    frost.material = .popover
    frost.blendingMode = .behindWindow
    frost.state = .active
    frost.addSubview(content)
    return frost
}

final class Note: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTextViewDelegate {
    let panel = PopupPanel(contentRect: NSMakeRect(0, 0, 416, 356),
                        styleMask: [.borderless],
                        backing: .buffered, defer: false)
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let domain = NSPopUpButton(frame: .zero, pullsDown: false)
    let reader = NSPopUpButton(frame: .zero, pullsDown: false)
    let editor = DragSurface(frame: NSMakeRect(0, 0, 416, 356))
    var compact = false
    let source = NSTextView()
    let result = NSTextView()
    let defaults = UserDefaults.standard
    let cloud = ProcessInfo.processInfo.environment["KNOW_ALL_CLOUD"] == "1"
    var hotKey: EventHotKeyRef?
    var handler: EventHandlerRef?
    var previous: NSRunningApplication?
    var request: URLSessionDataTask?
    var revision = 0
    let posterTerms = ["外婆，我的画册明天去打样。": "打样",
                       "今天在湖边加新了！": "加新",
                       "这本小志是无料，喜欢就拿吧。": "无料"]
    let examples = [
        "四周要留出血，可能得改完才能送印。", "已经排好了，等印厂打样。",
        "目前token不太够用了，可能要等gpt今天的额度重置之后再继续完成工作栈的搭建",
        "这个接口要带token", "这版先别出高保真，明天走查完再收口",
        "本季毛利率下降了", "我推今天出新周边了",
        "外婆，我的画册明天去打样。", "今天在湖边加新了！", "这本小志是无料，喜欢就拿吧。"
    ]

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel.delegate = self
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        let backdrop = editor
        panel.contentView = surface(editor, radius: 30)
        addMark(to: editor, x: 18, y: 306)
        button("×", in: editor, x: 369, y: 306, width: 32, action: #selector(dismissPanel), label: "关闭")
        button("复制", in: editor, x: 312, y: 156, width: 80, action: #selector(copyAnswer), label: "复制释义")
        let mode = NSTextField(labelWithString: cloud ? "云端" : "离线")
        mode.textColor = .secondaryLabelColor
        mode.frame = NSMakeRect(266, 163, 42, 20)
        editor.addSubview(mode)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.title = cloud ? "know-all · 云端预览" : "know-all · 离线示例"
        item.button?.title = "KNOW-ALL"
        let menu = NSMenu()
        let open = menu.addItem(withTitle: "读取复制的消息", action: #selector(readMessage), keyEquivalent: "")
        open.target = self
        if !cloud {
            menu.addItem(.separator())
            for message in examples {
                guard let term = posterTerms[message] else { continue }
                let demo = menu.addItem(withTitle: "浮窗演示 · " + term,
                                        action: #selector(preview(_:)), keyEquivalent: "")
                demo.target = self
                demo.representedObject = message
            }
            menu.addItem(.separator())
        }
        for (index, example) in examples.enumerated() {
            let entry = menu.addItem(withTitle: "示例 · " + String(example.prefix(18)),
                                     action: #selector(sample(_:)), keyEquivalent: "")
            entry.tag = index
            entry.target = self
        }
        menu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, _, pointer in
            guard let pointer = pointer else { return OSStatus(eventNotHandledErr) }
            Unmanaged<Note>.fromOpaque(pointer).takeUnretainedValue().readMessage()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        let id = EventHotKeyID(signature: 0x4B4E4F57, id: 1)
        if status == noErr && RegisterEventHotKey(UInt32(kVK_ANSI_J), UInt32(cmdKey | shiftKey),
            id, GetApplicationEventTarget(), 0, &hotKey) == noErr {
            open.title += "    ⇧⌘J"
        }
        domain.addItems(withTitles: ["理科", "商科", "设计", "二次元", "观鸟"])
        reader.addItems(withTitles: ["零背景", "略懂"])
        for (index, control) in [domain, reader].enumerated() {
            control.frame = NSMakeRect(64 + CGFloat(index) * 110, 306, 106, 30)
            control.target = self
            control.action = #selector(change(_:))
            editor.addSubview(control)
        }
        reader.selectItem(withTitle: defaults.string(forKey: "reader") ?? "零背景")
        addText(source, y: 204, height: 90)
        source.delegate = self
        addText(result, y: 16, height: 127)
        let tasks = NSSegmentedControl(labels: ["选词", "整句"], trackingMode: .momentary,
                                       target: self, action: #selector(translate(_:)))
        tasks.frame = NSMakeRect(14, 152, 236, 42)
        if #available(macOS 11.0, *) { tasks.controlSize = .large }
        tasks.segmentStyle = .rounded
        tasks.setWidth(110, forSegment: 0)
        tasks.setWidth(110, forSegment: 1)
        backdrop.addSubview(tasks)
        let swap = NSButton(title: "换消息", target: self, action: #selector(readMessage))
        swap.frame = NSMakeRect(275, 305, 92, 34)
        backdrop.addSubview(swap)
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, let window = self?.panel, window.isKeyWindow {
                window.close()
                return nil
            }
            return event
        }
    }

    func addText(_ text: NSTextView, y: CGFloat, height: CGFloat) {
        let scroll = NSScrollView(frame: NSMakeRect(16, y, 384, height))
        scroll.hasVerticalScroller = true
        text.frame = NSMakeRect(0, 0, 384, height)
        text.isEditable = false
        text.isSelectable = true
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        text.textContainerInset = NSMakeSize(13, 15)
        text.font = .systemFont(ofSize: 15)
        text.drawsBackground = false
        text.textColor = .labelColor
        scroll.drawsBackground = false
        scroll.documentView = text
        scroll.drawsBackground = true
        scroll.backgroundColor = NSColor.textBackgroundColor.withAlphaComponent(text === result ? 0.32 : 0.65)
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 17
        scroll.layer?.masksToBounds = true
        editor.addSubview(scroll)
    }

    private var answerText = ""

    func addMark(to host: NSView, x: CGFloat, y: CGFloat) {
        let frame = NSMakeRect(x, y, 32, 32)
        if let mark = NSImage(contentsOfFile: "macos/mark.svg") {
            mark.isTemplate = true
            let logo = NSImageView(frame: frame)
            logo.image = mark
            logo.imageScaling = .scaleProportionallyUpOrDown
            logo.setAccessibilityLabel("KNOW-ALL")
            host.addSubview(logo)
        } else {
            let letter = NSTextField(labelWithString: "K")
            letter.font = .boldSystemFont(ofSize: 24)
            letter.frame = frame
            host.addSubview(letter)
        }
    }

    func button(_ title: String, in host: NSView, x: CGFloat, y: CGFloat,
                width: CGFloat, action: Selector, label: String) {
        let b = NSButton(title: title, target: self, action: action)
        b.frame = NSMakeRect(x, y, width, 32)
        b.isBordered = false
        b.font = .systemFont(ofSize: title == "×" ? 22 : 14, weight: .medium)
        b.toolTip = label
        b.setAccessibilityLabel(label)
        host.addSubview(b)
    }

    @objc func dismissPanel() { panel.close() }

    @objc func copyAnswer() {
        guard !answerText.isEmpty else { NSSound.beep(); return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(answerText, forType: .string)
    }

    func install(_ view: NSView) {
        panel.makeFirstResponder(nil)
        let old = panel.frame
        let screen = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? old
        var frame = NSRect(origin: .zero, size: view.frame.size)
        frame.origin.x = max(screen.minX, min(old.midX - frame.width / 2, screen.maxX - frame.width))
        frame.origin.y = max(screen.minY, min(old.maxY - frame.height, screen.maxY - frame.height))
        panel.contentView = nil
        panel.setFrame(frame, display: false)
        panel.contentView = view
        panel.invalidateShadow()
    }

    @objc func expandEditor() {
        guard compact else { return }
        compact = false
        // Restore the same text view and its selection without triggering a new request.
        install(surface(editor, radius: 30))
    }

    func showStrip(_ term: String, _ explanation: String) {
        let title = NSTextField(labelWithString: term)
        title.font = .boldSystemFont(ofSize: 17)
        title.sizeToFit()
        let body = NSTextField(labelWithString: explanation)
        body.font = .systemFont(ofSize: 16, weight: .medium)
        body.sizeToFit()
        let split = ceil(title.frame.width) + 72
        let width = ceil(split + body.frame.width + 134)
        guard !explanation.contains(where: { $0.isNewline }),
              !term.contains(where: { $0.isNewline }),
              width <= min(720, (panel.screen?.visibleFrame.width ?? 720) - 16) else { return }
        let row = DragSurface(frame: NSMakeRect(0, 0, width, 68))
        addMark(to: row, x: 17, y: 18)
        title.setFrameOrigin(NSPoint(x: 54, y: floor((68 - title.frame.height) / 2)))
        row.addSubview(title)
        let rule = NSBox(frame: NSMakeRect(split, 19, 1, 30))
        rule.boxType = .separator
        row.addSubview(rule)
        body.setFrameOrigin(NSPoint(x: split + 15, y: floor((68 - body.frame.height) / 2)))
        row.addSubview(body)
        button("复制", in: row, x: width - 105, y: 18, width: 40, action: #selector(copyAnswer), label: "复制释义")
        button("⌄", in: row, x: width - 65, y: 18, width: 27, action: #selector(expandEditor), label: "展开原文和选项")
        button("×", in: row, x: width - 39, y: 18, width: 30, action: #selector(dismissPanel), label: "关闭")
        compact = true
        install(surface(row, radius: 34))
    }

    @objc func readMessage() {
        show(NSPasteboard.general.string(forType: .string) ?? "")
    }

    @objc func preview(_ sender: NSMenuItem) {
        guard !cloud, let message = sender.representedObject as? String,
              let term = posterTerms[message] else { return }
        show(message)
        source.setSelectedRange((message as NSString).range(of: term))
        explain(single: true)
    }

    @objc func sample(_ sender: NSMenuItem) { show(examples[sender.tag]) }

    func show(_ text: String) {
        if !NSApp.isActive { previous = NSWorkspace.shared.frontmostApplication }
        expandEditor()
        source.string = text.trimmingCharacters(in: .whitespacesAndNewlines)
        source.setSelectedRange(NSMakeRange(0, 0))
        source.scrollToBeginningOfDocument(nil)
        let first = source.string.prefix { !"。！？\n".contains($0) }.lowercased()
        let hints = [["token","gpt","接口","算法","cppn","函数"], ["毛利","融资","营收","估值"],
                     ["走查","高保真","排版","原型","送印","印厂","打样"], ["我推","周边","同人","番剧","无料"], ["观鸟","加新"]]
        let guess = hints.firstIndex { words in words.contains { first.contains($0) } }
        domain.selectItem(at: guess ?? min(hints.count - 1, max(0, defaults.integer(forKey: "domain"))))
        reset()
        let point = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
            let rect = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: max(rect.minX, min(point.x + 8, rect.maxX - panel.frame.width)),
                                         y: max(rect.minY, min(point.y - panel.frame.height, rect.maxY - panel.frame.height))))
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(source)
    }

    @objc func change(_ sender: NSPopUpButton) {
        defaults.set(domain.indexOfSelectedItem, forKey: "domain")
        defaults.set(reader.titleOfSelectedItem, forKey: "reader")
        reset()
    }

    func textViewDidChangeSelection(_ notification: Notification) { if !compact { reset() } }

    func reset() {
        answerText = ""
        revision += 1
        request?.cancel()
        source.selectedTextAttributes = [.backgroundColor: NSColor.labelColor.withAlphaComponent(0.18)]
        result.font = .systemFont(ofSize: 17, weight: .medium)
        result.string = source.string.isEmpty ? "复制消息后点「换消息」。" : "选中一个词，或点「整句」。"
    }

    func windowWillClose(_ notification: Notification) {
        expandEditor()
        source.string = ""
        reset()
        result.string = ""
        previous?.activate(options: [])
        previous = nil
    }

    @objc func translate(_ sender: NSSegmentedControl) {
        guard sender.selectedSegment >= 0 else { return }
        explain(single: sender.selectedSegment == 0)
    }

    func explain(single: Bool) {
        let text = source.string
        guard !text.isEmpty else { return }
        reset()
        let raw = source.selectedRange()
        guard let range = Range(raw, in: text) else { return }
        let word = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        if single && word.isEmpty { result.string = "请先拖选一个词。"; return }
        let stops = "。！？!?\n"
        let left = text[..<range.lowerBound].lastIndex { stops.contains($0) }.map { text.index(after: $0) } ?? text.startIndex
        var right = range.upperBound
        if range.isEmpty || !stops.contains(text[text.index(before: right)]) {
            right = text[right...].firstIndex { stops.contains($0) }.map { text.index(after: $0) } ?? text.endIndex
        }
        var context = String(text[left..<right]).trimmingCharacters(in: .whitespacesAndNewlines)
        if context.isEmpty || context.unicodeScalars.count > 4000 {
            result.string = "请复制一条较短的完整消息（最多 4000 字）。"
            return
        }
        let current = revision
        if cloud {
            let alert = NSAlert()
            alert.messageText = single ? "解释「" + word + "」" : "改写整句"
            alert.informativeText = "以下文字、行业和熟悉程度将发给 OpenAI。可删减上下文。"
            let field = NSTextField(frame: NSMakeRect(0, 0, 340, 90))
            field.stringValue = context
            field.cell?.isScrollable = false
            field.cell?.wraps = true
            alert.accessoryView = field
            alert.addButton(withTitle: "发送")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn, revision == current else { return }
            context = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !context.isEmpty && (!single || context.contains(word)) else {
                result.string = "请保留选中的词或待改写的原文。"
                return
            }
        }
        let data = ["focus": single ? word : context, "context": context,
                    "task": single ? "word" : "sentence", "domain": domain.titleOfSelectedItem ?? "理科",
                    "level": reader.titleOfSelectedItem ?? "零背景"]
        var call = URLRequest(url: URL(string: "http://127.0.0.1:18764/explain")!)
        call.httpMethod = "POST"
        call.timeoutInterval = 25
        call.setValue("application/json", forHTTPHeaderField: "Content-Type")
        call.setValue("mac", forHTTPHeaderField: "X-Know-All")
        call.httpBody = try? JSONEncoder().encode(data)
        result.string = "正在解释…"
        request = URLSession.shared.dataTask(with: call) { bytes, response, error in
            DispatchQueue.main.async {
                guard current == self.revision else { return }
                if let bytes = bytes, let answer = try? JSONDecoder().decode(Answer.self, from: bytes) {
                    self.result.string = (answer.needs_context && self.cloud ? "需要更多上下文 · " : "") + answer.text
                    if !answer.needs_context {
                        self.answerText = answer.text
                        self.showStrip(single ? word : "整句", answer.text)
                    }
                } else {
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    self.result.string = "请求失败（" + String(status) + "）。检查服务或密钥，点击原按钮重试。"
                }
                self.result.scrollToBeginningOfDocument(nil)
            }
        }
        request?.resume()
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let note = Note()
app.delegate = note
app.run()
