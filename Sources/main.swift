// PadLinker（iPad自動拡張）— ログインしたら、近くの iPad を Sidecar の拡張ディスプレイとして自動でつなぐメニューバー常駐アプリ。
// Apple が公開していないフレームワーク SidecarCore を使う（macOS 27.2.1 で動作確認）。そのため Mac App Store には出せない。
import AppKit
import ServiceManagement

// MARK: - 言語

enum Lang {
    static let isJapanese: Bool = {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--lang"), i + 1 < args.count { return args[i + 1] == "ja" }
        return (Locale.preferredLanguages.first ?? "").hasPrefix("ja")
    }()
}

func L(_ ja: String, _ en: String) -> String { Lang.isJapanese ? ja : en }

enum Product {
    static let slug = "padlinker"
    static let page = URL(string: Lang.isJapanese ? "https://padlinker.gigowat.com/index.ja.html" : "https://padlinker.gigowat.com/index.en.html")!
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?" }
}

// MARK: - SidecarCore の薄いラッパー

final class Sidecar {
    private let manager: NSObject?
    private typealias DeviceFn = @convention(c) (NSObject, Selector, NSObject, @escaping @convention(block) (NSError?) -> Void) -> Void

    init() {
        dlopen("/System/Library/PrivateFrameworks/SidecarCore.framework/SidecarCore", RTLD_NOW)
        if let cls = NSClassFromString("SidecarDisplayManager") as? NSObject.Type,
           cls.responds(to: NSSelectorFromString("sharedManager")) {
            manager = cls.perform(NSSelectorFromString("sharedManager"))?.takeUnretainedValue() as? NSObject
        } else {
            manager = nil
        }
    }

    var available: Bool { manager != nil }

    private func list(_ key: String) -> [NSObject] {
        guard let m = manager, m.responds(to: NSSelectorFromString(key)) else { return [] }
        return m.value(forKey: key) as? [NSObject] ?? []
    }

    var devices: [NSObject] { list("devices") }
    var connected: [NSObject] { list("connectedDevices") }

    // identifier は NSUUID（文字列ではない）
    static func id(_ d: NSObject) -> String {
        if let u = d.value(forKey: "identifier") as? NSUUID { return u.uuidString }
        return (d.value(forKey: "identifier") as? String) ?? name(d)
    }
    static func name(_ d: NSObject) -> String { (d.value(forKey: "name") as? String) ?? "iPad" }

    // 試験用：存在しない仮の iPad（defaults の testFakeDevice が true のときだけ使う）。
    // これに接続させると必ず失敗するので、再試行の上限を確かめられる。
    func makeFake() -> NSObject? {
        guard let dc = NSClassFromString("SidecarDevice") as? NSObject.Type else { return nil }
        typealias Init = @convention(c) (AnyObject, Selector, AnyObject, AnyObject, AnyObject) -> AnyObject
        let sel = NSSelectorFromString("initWithIdentifier:model:name:")
        guard let raw = dc.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue(),
              let imp = class_getMethodImplementation(dc, sel) else { return nil }
        let f = unsafeBitCast(imp, to: Init.self)
        return f(raw, sel, UUID() as NSUUID, "iPad13,8" as NSString, "Test iPad" as NSString) as? NSObject
    }

    private func call(_ sel: String, _ dev: NSObject, _ done: @escaping (NSError?) -> Void) {
        guard let m = manager else { done(NSError(domain: "Sidecar", code: -1)); return }
        let s = NSSelectorFromString(sel)
        guard m.responds(to: s) else { done(NSError(domain: "Sidecar", code: -2)); return }
        let f = unsafeBitCast(m.method(for: s), to: DeviceFn.self)
        f(m, s, dev) { err in DispatchQueue.main.async { done(err) } }
    }

    func connect(_ d: NSObject, _ done: @escaping (NSError?) -> Void) { call("connectToDevice:completion:", d, done) }
    func disconnect(_ d: NSObject, _ done: @escaping (NSError?) -> Void) { call("disconnectFromDevice:completion:", d, done) }
}

// MARK: - アプリ本体

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let sidecar = Sidecar()
    var item: NSStatusItem!
    var timer: Timer?
    var connecting = false
    var pausedByUser = false          // 手動で切断したら、次のスリープ復帰・ロック解除・再起動まで自動接続しない
    var nextTry = Date.distantPast
    var lastMessage = ""
    // 接続に失敗するたびに macOS がエラーのダイアログを出す（アプリからは止められない）。
    // そのため試す回数をきびしく絞る（試作では一晩じゅう75秒おきに試し直し、ダイアログが数百枚たまった）。
    let maxFailures = 2
    var failures = 0                  // 続けて失敗した回数。画面復帰・ロック解除・手動接続で0に戻す
    var screensAsleep = false
    var sessionActive = true

    let d = UserDefaults.standard
    var autoConnect: Bool {
        get { d.object(forKey: "autoConnect") as? Bool ?? true }
        set { d.set(newValue, forKey: "autoConnect") }
    }
    var dimWithMac: Bool {
        get { d.object(forKey: "dimWithMac") as? Bool ?? true }
        set { d.set(newValue, forKey: "dimWithMac") }
    }
    var checkUpdates: Bool {
        get { d.object(forKey: "checkUpdates") as? Bool ?? true }
        set { d.set(newValue, forKey: "checkUpdates") }
    }
    var targetID: String? {
        get { d.string(forKey: "targetID") }
        set { d.set(newValue, forKey: "targetID") }
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        updateIcon()

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(woke), name: NSWorkspace.didWakeNotification, object: nil)
        ws.addObserver(self, selector: #selector(woke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        ws.addObserver(self, selector: #selector(woke), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        ws.addObserver(self, selector: #selector(sessionResigned), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        ws.addObserver(self, selector: #selector(screensSlept), name: NSWorkspace.screensDidSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(screensWoke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        ws.addObserver(self, selector: #selector(screensWoke), name: NSWorkspace.didWakeNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(woke),
            name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)

        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.tick() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.tick() }

        // 起動の引数 --enable-login でログイン項目に入れる（入れ替えのときにスクリプトから使う）
        if CommandLine.arguments.contains("--enable-login"), SMAppService.mainApp.status != .enabled {
            try? SMAppService.mainApp.register()
        }

        // 新しい版の確認（gigowat の Mac アプリ共通の部品。原本は ~/総合/GigowatUpdater、写しを直接直さない）
        if checkUpdates { GigowatUpdater.shared.checkOnLaunch(slug: Product.slug) }
    }

    // MARK: 記録（~/Library/Logs/PadLinker.log）

    func log(_ s: String) {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/PadLinker.log")
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(s)\n"
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
        else { try? line.write(to: url, atomically: true, encoding: .utf8) }
    }

    // MARK: Mac の画面が消えたら iPad を黒い窓で覆う

    var blackouts: [NSWindow] = []

    @objc func sessionResigned() { sessionActive = false }

    // 画面がロック中か（ロック中は接続を試さない）
    var screenLocked: Bool {
        guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (dict["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }

    /// 接続中のディスプレイがすべてスリープしているか（TapBar の TouchBarServer の DisplayState.allAsleep と同じ判定）
    static func allDisplaysAsleep() -> Bool {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return false }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return false }
        return ids.prefix(Int(count)).allSatisfy { CGDisplayIsAsleep($0) != 0 }
    }

    // Mac の画面が消えたら Sidecar を切る。Sidecar 中の iPad は Mac の画面の一部なので、黒い窓で覆っても
    // Mac のロック画面がその上に出てしまう。切れば iPad は自分の自動ロックで画面を消す。
    // 画面が点いてロックが解けたら、自動接続がオフでもつなぎ直す。
    var releasedForSleep = false

    @objc func screensSlept() {
        screensAsleep = true
        guard dimWithMac else { return }
        let connected = sidecar.connected
        if !connected.isEmpty {
            releasedForSleep = true
            log("screens slept → disconnect \(connected.count) Sidecar device(s)")
            for dev in connected {
                sidecar.disconnect(dev) { [weak self] err in
                    guard let self else { return }
                    if let err { self.log("disconnect failed \(err.code) → cover instead"); self.coverSidecarScreens() }
                    self.updateIcon()
                }
            }
            return
        }
        coverSidecarScreens()
    }

    // 切れなかったときの予備：iPad の画面を黒い窓で覆う
    func coverSidecarScreens() {
        removeBlackouts()
        let sidecarScreens = NSScreen.screens.filter { $0.localizedName.localizedCaseInsensitiveContains("Sidecar") }
        for s in sidecarScreens {
            let w = NSWindow(contentRect: s.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.setFrame(s.frame, display: true)
            w.backgroundColor = .black
            w.isOpaque = true
            w.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            w.isReleasedWhenClosed = false
            w.orderFrontRegardless()
            blackouts.append(w)
        }
        log("screens slept → cover \(sidecarScreens.count) Sidecar screen(s)")
    }

    @objc func screensWoke() {
        // Sidecar を切るとディスプレイの構成が変わり、画面が消えたままでも通知が来ることがある。
        // 本当に点いたかは CGDisplayIsAsleep で確かめる（消えたままつなぎ直すと、また切って…を繰り返す）
        if screensAsleep && AppDelegate.allDisplaysAsleep() { return }
        screensAsleep = false
        if !blackouts.isEmpty { log("screens woke → uncover") }
        removeBlackouts()
    }

    func removeBlackouts() {
        blackouts.forEach { $0.orderOut(nil) }
        blackouts.removeAll()
    }

    @objc func woke() {
        pausedByUser = false
        sessionActive = true
        failures = 0
        nextTry = .distantPast
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.tick() }
    }

    // MARK: 接続

    lazy var fakeDevice: NSObject? = sidecar.makeFake()

    // 接続先：選んだ iPad、未選択なら最初に見つかった iPad
    func target() -> NSObject? {
        if d.bool(forKey: "testFakeDevice") { return fakeDevice }
        let list = sidecar.devices.filter { ($0.value(forKey: "offersAdditionalDisplay") as? Bool) ?? true }
        if let t = targetID, let dev = list.first(where: { Sidecar.id($0) == t || Sidecar.name($0) == t }) {
            if Sidecar.id(dev) != t { targetID = Sidecar.id(dev) }   // 名前で保存されていたら ID に置き換える
            return dev
        }
        return targetID == nil ? list.first : nil
    }

    func isConnected(_ dev: NSObject) -> Bool { sidecar.connected.contains { Sidecar.id($0) == Sidecar.id(dev) } }

    func tick() {
        updateIcon()
        // macOS が画面の復帰時に自分でつなぎ直すこともある（2026-12-09 の試験ではそうなった）
        if releasedForSleep, !screensAsleep, !sidecar.connected.isEmpty {
            releasedForSleep = false
            log("reconnected by macOS")
        }
        guard autoConnect || releasedForSleep, !pausedByUser, !connecting, Date() >= nextTry,
              failures < maxFailures,                       // 続けて失敗したら、次のきっかけまで試さない
              !screensAsleep, sessionActive, !screenLocked, // 画面が消えている・ロック中は試さない
              !AppDelegate.allDisplaysAsleep(),
              let dev = target(), !isConnected(dev) else { return }
        connect(dev)
    }

    func connect(_ dev: NSObject) {
        connecting = true
        lastMessage = L("\(Sidecar.name(dev)) に接続中…", "Connecting to \(Sidecar.name(dev))…")
        updateIcon()
        sidecar.connect(dev) { [weak self] err in
            guard let self else { return }
            self.connecting = false
            if let err {
                self.failures += 1
                let gaveUp = self.failures >= self.maxFailures
                self.lastMessage = gaveUp
                    ? L("接続できませんでした（\(err.code)）。画面が点くかロックを解除したら、また試します",
                        "Couldn't connect (\(err.code)). Will try again after the screen wakes or unlocks")
                    : L("接続できませんでした（\(err.code)）", "Couldn't connect (\(err.code))")
                self.nextTry = Date().addingTimeInterval(120)
                self.log("connect failed \(err.code) (#\(self.failures))\(gaveUp ? " → paused" : "")")
            } else {
                self.failures = 0
                self.releasedForSleep = false
                self.log("connected")
                self.lastMessage = ""
                if self.targetID == nil { self.targetID = Sidecar.id(dev) }
            }
            self.updateIcon()
        }
    }

    func updateIcon() {
        let on = !sidecar.connected.isEmpty
        let img = NSImage(systemSymbolName: on ? "ipad.landscape.badge.play" : "ipad.landscape", accessibilityDescription: "PadLinker")
            ?? NSImage(systemSymbolName: "ipad.landscape", accessibilityDescription: "PadLinker")
        img?.isTemplate = true
        item.button?.image = img
        item.button?.appearsDisabled = !on && !connecting
    }

    // MARK: メニュー

    @discardableResult
    func add(_ menu: NSMenu, _ title: String, _ action: Selector?, on: Bool? = nil, enabled: Bool = true) -> NSMenuItem {
        let mi = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        if action != nil { mi.target = self }
        if let on { mi.state = on ? .on : .off }
        mi.isEnabled = enabled
        return mi
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if !sidecar.available {
            add(menu, L("Sidecar を使えません（macOS の仕様が変わった可能性があります）",
                        "Sidecar is unavailable (macOS may have changed)"), nil, enabled: false)
        } else {
            let connected = sidecar.connected
            let status: String
            if connecting { status = lastMessage }
            else if let c = connected.first { status = L("接続中：\(Sidecar.name(c))", "Connected: \(Sidecar.name(c))") }
            else if !lastMessage.isEmpty { status = lastMessage }
            else if target() == nil { status = L("iPad が見つかりません", "No iPad found") }
            else { status = pausedByUser ? L("未接続（手動で切断中）", "Not connected (disconnected manually)") : L("未接続", "Not connected") }
            add(menu, status, nil, enabled: false)
            menu.addItem(.separator())

            if connected.isEmpty {
                add(menu, L("今すぐ接続", "Connect Now"), #selector(connectNow), enabled: target() != nil && !connecting)
            } else {
                add(menu, L("切断", "Disconnect"), #selector(disconnectNow))
            }

            let sub = NSMenu()
            let all = sidecar.devices
            if all.isEmpty { add(sub, L("（見つかりません）", "(None found)"), nil, enabled: false) }
            for dev in all {
                let mi = add(sub, Sidecar.name(dev), #selector(pickDevice(_:)),
                             on: (targetID ?? all.first.map(Sidecar.id)) == Sidecar.id(dev))
                mi.representedObject = Sidecar.id(dev)
            }
            let parent = menu.addItem(withTitle: L("接続する iPad", "iPad to Connect"), action: nil, keyEquivalent: "")
            menu.setSubmenu(sub, for: parent)
        }

        menu.addItem(.separator())
        add(menu, L("自動で接続する", "Connect Automatically"), #selector(toggleAuto), on: autoConnect)
        add(menu, L("Mac の画面が消えたら iPad も消す（接続を切る）", "Turn Off iPad When Mac Displays Sleep (Disconnect)"), #selector(toggleDim), on: dimWithMac)
        add(menu, L("ログイン時に起動", "Open at Login"), #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled)

        menu.addItem(.separator())
        add(menu, L("起動時に新しい版を確認する", "Check for Updates at Launch"), #selector(toggleUpdates), on: checkUpdates)
        add(menu, L("新しい版を確認…", "Check for Updates…"), #selector(checkNow))
        add(menu, L("PadLinker について（版 \(Product.version)）", "About PadLinker (v\(Product.version))"), #selector(openPage))
        menu.addItem(.separator())
        menu.addItem(withTitle: L("PadLinker を終了", "Quit PadLinker"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc func connectNow() {
        pausedByUser = false
        failures = 0
        nextTry = .distantPast
        if let dev = target() { connect(dev) }
    }

    @objc func disconnectNow() {
        pausedByUser = true
        releasedForSleep = false
        for dev in sidecar.connected { sidecar.disconnect(dev) { [weak self] _ in self?.updateIcon() } }
    }

    @objc func pickDevice(_ sender: NSMenuItem) {
        targetID = sender.representedObject as? String
        failures = 0
        nextTry = .distantPast
        tick()
    }

    @objc func toggleAuto() {
        autoConnect.toggle()
        if autoConnect { pausedByUser = false; failures = 0; nextTry = .distantPast; tick() }
    }

    @objc func toggleDim() {
        dimWithMac.toggle()
        if !dimWithMac { removeBlackouts() }
    }

    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            let alert = NSAlert()
            alert.messageText = L("ログイン項目を変更できませんでした", "Couldn't change the login item")
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    @objc func toggleUpdates() { checkUpdates.toggle() }
    @MainActor @objc func checkNow() { GigowatUpdater.shared.checkNow(slug: Product.slug) }
    @objc func openPage() { NSWorkspace.shared.open(Product.page) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
