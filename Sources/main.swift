// SmoothWheel — smooth scrolling for non-Apple mice on macOS.
// Author: chillboizz
// Intercepts discrete wheel ticks with a CGEventTap, swallows them, and replays
// them as a stream of pixel-precise (continuous) scroll events with ease-out.

import Cocoa
import CoreBluetooth
import IOKit
import ServiceManagement

// MARK: - Settings (persisted in UserDefaults: com.chillboizz.smoothwheel)

enum Settings {
    private static let d = UserDefaults.standard

    static func register() {
        d.register(defaults: [
            "enabled": true,
            "reverse": false,       // reverse wheel direction (mouse only, trackpad untouched)
            "stepPixels": 60.0,     // vertical: pixels per wheel tick
            "smoothness": 0.07,     // vertical: ease-out time constant in seconds (bigger = longer glide)
            "stepPixelsH": 60.0,    // horizontal (tilt / thumb wheel / Shift + wheel)
            "smoothnessH": 0.07,
            "acceleration": 0.35,   // extra multiplier per consecutive fast tick
            "maxMultiplier": 6.0,   // acceleration cap
            "ctrlSwitchSpaces": true, // Ctrl + horizontal wheel switches desktops (Spaces)
            // Ctrl + mouse side buttons (4/5) = Mission Control / App Windows.
            // Renamed from "ctrlVerticalArrows" (which gated the old Ctrl + vertical wheel gesture)
            // so an upgrading user who had switched that one off does not inherit it switched off.
            "ctrlSideButtons": true,
            "spaceReverse": false,    // flip the direction of the Ctrl + desktop / wheel gestures
            "sideButtons": true,      // mouse buttons 4/5 -> Back/Forward keys in apps listed below
            "middleClickLock": true,  // double middle click (wheel press) locks the screen
            "showBattery": true,      // show the Bluetooth mouse battery % next to the menu bar icon
            // UI language: "vi" or "en"; defaults to the system language.
            "language": Locale.preferredLanguages.first?.hasPrefix("vi") == true ? "vi" : "en",
        ])
    }

    static var middleClickLock: Bool { get { d.bool(forKey: "middleClickLock") } set { d.set(newValue, forKey: "middleClickLock") } }
    static var showBattery: Bool { get { d.bool(forKey: "showBattery") } set { d.set(newValue, forKey: "showBattery") } }
    static var language: String { get { d.string(forKey: "language") ?? "en" } set { d.set(newValue, forKey: "language") } }

    /// Apps that ignore mouse buttons 4/5, with the keys they use for Back / Forward
    /// (nil = leave that button alone in this app).
    static let sideButtonApps: [String: (back: KeyCombo?, forward: KeyCombo?)] = {
        let cmdBrackets = (back: KeyCombo.cmdLeftBracket as KeyCombo?, forward: KeyCombo.cmdRightBracket as KeyCombo?)
        let escBack = (back: KeyCombo.escape as KeyCombo?, forward: nil as KeyCombo?)
        return [
            "com.apple.Safari": cmdBrackets,
            "com.apple.SafariTechnologyPreview": cmdBrackets,
            "com.apple.finder": cmdBrackets,
            "ru.keepcoder.Telegram": escBack,   // Telegram for macOS
            "org.telegram.desktop": escBack,    // Telegram Desktop (Qt)
        ]
    }()

    static var sideButtons: Bool { get { d.bool(forKey: "sideButtons") } set { d.set(newValue, forKey: "sideButtons") } }

    static var ctrlSwitchSpaces: Bool { get { d.bool(forKey: "ctrlSwitchSpaces") } set { d.set(newValue, forKey: "ctrlSwitchSpaces") } }
    static var ctrlSideButtons: Bool { get { d.bool(forKey: "ctrlSideButtons") } set { d.set(newValue, forKey: "ctrlSideButtons") } }
    static var spaceReverse: Bool { get { d.bool(forKey: "spaceReverse") } set { d.set(newValue, forKey: "spaceReverse") } }

    static var enabled: Bool { get { d.bool(forKey: "enabled") } set { d.set(newValue, forKey: "enabled") } }
    static var reverse: Bool { get { d.bool(forKey: "reverse") } set { d.set(newValue, forKey: "reverse") } }
    // Speed and smoothness per axis: 0 = vertical, 1 = horizontal.
    // Vertical keeps the original keys so previously saved values carry over.
    private static func axisKey(_ base: String, _ axis: Int) -> String { axis == 0 ? base : base + "H" }
    static func stepPixels(_ axis: Int) -> Double { d.double(forKey: axisKey("stepPixels", axis)) }
    static func setStepPixels(_ v: Double, _ axis: Int) { d.set(v, forKey: axisKey("stepPixels", axis)) }
    static func smoothness(_ axis: Int) -> Double { d.double(forKey: axisKey("smoothness", axis)) }
    static func setSmoothness(_ v: Double, _ axis: Int) { d.set(v, forKey: axisKey("smoothness", axis)) }
    static func resetScrollFeel() {
        for axis in 0...1 {
            d.removeObject(forKey: axisKey("stepPixels", axis))
            d.removeObject(forKey: axisKey("smoothness", axis))
        }
    }
    static var acceleration: Double { d.double(forKey: "acceleration") }
    static var maxMultiplier: Double { d.double(forKey: "maxMultiplier") }
}

/// Picks the Vietnamese or English text for the current UI language.
func tr(_ vi: String, _ en: String) -> String { Settings.language == "vi" ? vi : en }

// MARK: - Scroll animation

final class AxisState {
    var remaining = 0.0   // pixels still to be scrolled
    var carry = 0.0       // sub-pixel remainder carried between frames
    var lastTick = 0.0
    var lastDir = 0.0
    var streak = 0.0      // consecutive fast notches (fractional for hi-res wheels)
}

final class SmoothScroller {
    /// Tag written into events we post, so the tap lets them through.
    static let marker: Int64 = 0x5357_484C // "SWHL"
    /// Ticks closer together than this count as a "fast" streak for acceleration.
    private let streakWindow = 0.09

    private let axes = [AxisState(), AxisState()] // 0 = vertical, 1 = horizontal
    private var timer: DispatchSourceTimer?
    private var lastFrame = 0.0

    /// amount: signed tick size, normally ±1 (fractional for hi-res wheels).
    func addTick(axis: Int, amount: Double) {
        let now = CACurrentMediaTime()
        let a = axes[axis]
        let dir = amount > 0 ? 1.0 : -1.0
        if dir != a.lastDir {
            // Direction change: stop the current glide immediately so it feels responsive.
            a.remaining = 0; a.carry = 0; a.streak = 0
        } else if now - a.lastTick < streakWindow {
            // Count by notch size so hi-res wheels (many tiny events) don't over-accelerate.
            a.streak += abs(amount)
        } else {
            a.streak = 0
        }
        a.lastTick = now
        a.lastDir = dir
        let mult = min(Settings.maxMultiplier, 1 + Settings.acceleration * a.streak)
        a.remaining += amount * Settings.stepPixels(axis) * mult
        start()
    }

    private func start() {
        guard timer == nil else { return }
        let fps = Double(NSScreen.screens.map(\.maximumFramesPerSecond).max() ?? 60)
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now(), repeating: 1 / max(fps, 60), leeway: .nanoseconds(0))
        t.setEventHandler { [weak self] in self?.frame() }
        lastFrame = CACurrentMediaTime()
        timer = t
        t.resume()
    }

    private func stop() {
        timer?.cancel()
        timer = nil
    }

    private func frame() {
        let now = CACurrentMediaTime()
        let dt = min(now - lastFrame, 0.05)
        lastFrame = now

        var out: [Int32] = [0, 0]
        var active = false
        for (i, a) in axes.enumerated() where a.remaining != 0 {
            let k = 1 - exp(-dt / max(Settings.smoothness(i), 0.005))
            let step = a.remaining * k
            a.remaining -= step
            let total = step + a.carry
            let px = total.rounded(.towardZero)
            a.carry = total - px
            out[i] = Int32(px)
            if abs(a.remaining) < 0.5 {
                a.remaining = 0; a.carry = 0
            } else {
                active = true
            }
        }

        if out[0] != 0 || out[1] != 0,
           let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                           wheelCount: 2, wheel1: out[0], wheel2: out[1], wheel3: 0) {
            e.flags = []
            e.setIntegerValueField(.eventSourceUserData, value: Self.marker)
            e.post(tap: .cghidEventTap)
        }
        if !active { stop() }
    }
}

// MARK: - Ctrl + wheel gestures

/// Sends the Mission Control shortcuts Ctrl + arrow key:
/// left/right = move a space, up = Mission Control, down = application windows.
final class CtrlArrows {
    enum Arrow: CGKeyCode {
        case left = 123, right = 124, down = 125, up = 126 // kVK_*Arrow
    }

    /// Minimum time between two shortcuts, so one flick of the wheel fires once.
    private let cooldown = 0.45
    private var lastSend = 0.0

    /// `immediate` skips the cooldown: a button click is one deliberate gesture already,
    /// unlike a wheel flick that arrives as a burst of ticks. It also leaves `lastSend` alone —
    /// the cooldown belongs to the wheel, and a button press must not mute the next flick.
    func send(_ arrow: Arrow, immediate: Bool = false) {
        if !immediate {
            let now = CACurrentMediaTime()
            guard now - lastSend >= cooldown else { return }
            lastSend = now
        }
        // Real arrow keys carry the Fn + numeric-pad flags; mimic them so the hotkey matches.
        postKey(arrow.rawValue, flags: [.maskControl, .maskSecondaryFn, .maskNumericPad])
    }
}

struct KeyCombo {
    let code: CGKeyCode
    let flags: CGEventFlags

    static let cmdLeftBracket = KeyCombo(code: 33, flags: .maskCommand)  // kVK_ANSI_LeftBracket
    static let cmdRightBracket = KeyCombo(code: 30, flags: .maskCommand) // kVK_ANSI_RightBracket
    static let escape = KeyCombo(code: 53, flags: [])                    // kVK_Escape

    func post() { postKey(code, flags: flags) }
}

/// Posts a key press (down + up) with the given modifiers.
func postKey(_ code: CGKeyCode, flags: CGEventFlags) {
    for down in [true, false] {
        guard let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { continue }
        e.flags = flags
        e.setIntegerValueField(.eventSourceUserData, value: SmoothScroller.marker)
        e.post(tap: .cghidEventTap)
    }
}

/// Locks the screen like Apple menu > Lock Screen. Uses the private login.framework call
/// when available, otherwise the system shortcut Ctrl+Cmd+Q.
func lockScreen() {
    typealias LockFn = @convention(c) () -> Void
    if let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
       let sym = dlsym(handle, "SACLockScreenImmediate") {
        unsafeBitCast(sym, to: LockFn.self)()
    } else {
        postKey(12, flags: [.maskControl, .maskCommand]) // kVK_ANSI_Q
    }
}

// MARK: - Mouse battery

/// Battery level of connected wireless mice — the value the Bluetooth menu shows.
/// Bluetooth LE mice are read through the standard GATT Battery Service; Apple mice
/// publish theirs in IOKit as "BatteryPercent".
final class BatteryMonitor: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private static let batteryService = CBUUID(string: "180F")
    private static let batteryLevel = CBUUID(string: "2A19")
    /// Re-check for mice that connected later and refresh levels that are not notified.
    private let pollInterval = 60.0

    private var central: CBCentralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var bleLevels: [UUID: Int] = [:]
    private var iokitLevels: [String: Int] = [:]
    private var timer: Timer?
    var onChange: (() -> Void)?

    /// The mouse with the lowest battery, if any is known.
    var reading: (name: String, percent: Int)? {
        let ble = bleLevels.compactMap { id, pct in peripherals[id].map { ($0.name ?? "Mouse", pct) } }
        return (ble + iokitLevels.map { ($0.key, $0.value) }).min { $0.1 < $1.1 }
    }

    /// Bluetooth permission was refused in System Settings.
    var bluetoothDenied: Bool { CBManager.authorization == .denied || CBManager.authorization == .restricted }

    func start() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: .main) // asks for Bluetooth permission once
        timer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { [weak self] _ in self?.refresh() }
        refresh()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        central?.delegate = nil
        central = nil
        peripherals.removeAll()
        bleLevels.removeAll()
        iokitLevels.removeAll()
        onChange?()
    }

    private func refresh() {
        let mice = Self.bluetoothMice()
        let apple = mice.compactMapValues { $0 }
        if apple != iokitLevels { iokitLevels = apple; onChange?() }

        guard let central, central.state == .poweredOn else { return }
        let connected = central.retrieveConnectedPeripherals(withServices: [Self.batteryService])
            .filter { mice.keys.contains($0.name ?? "") }
        let ids = Set(connected.map(\.identifier))
        if peripherals.keys.contains(where: { !ids.contains($0) }) { // a mouse went away
            peripherals = peripherals.filter { ids.contains($0.key) }
            bleLevels = bleLevels.filter { ids.contains($0.key) }
            onChange?()
        }
        for p in connected {
            if let known = peripherals[p.identifier] {
                known.services?.flatMap { $0.characteristics ?? [] }
                    .filter { $0.uuid == Self.batteryLevel }.forEach { known.readValue(for: $0) }
            } else {
                peripherals[p.identifier] = p
                p.delegate = self
                central.connect(p) // already connected to the Mac; this just lets us talk to it
            }
        }
    }

    /// Product names of Bluetooth HID devices that act as a mouse, with their IOKit
    /// battery level when the device publishes one (Apple mice).
    private static func bluetoothMice() -> [String: Int?] {
        var mice: [String: Int?] = [:]
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDDevice"), &iterator) == KERN_SUCCESS
        else { return mice }
        defer { IOObjectRelease(iterator) }
        var device = IOIteratorNext(iterator)
        while device != 0 {
            func property(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(device, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            }
            let usages = property("DeviceUsagePairs") as? [[String: Int]] ?? []
            if (property("Transport") as? String)?.hasPrefix("Bluetooth") == true,
               let name = property("Product") as? String,
               usages.contains(where: { $0["DeviceUsagePage"] == 1 && $0["DeviceUsage"] == 2 }) { // Generic Desktop / Mouse
                mice[name] = property("BatteryPercent") as? Int
            }
            IOObjectRelease(device)
            device = IOIteratorNext(iterator)
        }
        return mice
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        refresh()
        onChange?() // permission may have changed
    }

    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        p.discoverServices([Self.batteryService])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        peripherals[p.identifier] = nil
        if bleLevels.removeValue(forKey: p.identifier) != nil { onChange?() }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        p.services?.filter { $0.uuid == Self.batteryService }
            .forEach { p.discoverCharacteristics([Self.batteryLevel], for: $0) }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] where c.uuid == Self.batteryLevel {
            p.readValue(for: c)
            if c.properties.contains(.notify) { p.setNotifyValue(true, for: c) }
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard c.uuid == Self.batteryLevel, let value = c.value?.first else { return }
        let percent = min(Int(value), 100)
        if bleLevels[p.identifier] != percent {
            bleLevels[p.identifier] = percent
            onChange?()
        }
    }
}

// MARK: - Menu slider

/// NSSlider that reports changes through a closure.
final class MenuSlider: NSSlider {
    var onChange: ((Double) -> Void)?

    convenience init(value: Double, minValue: Double, maxValue: Double) {
        self.init(frame: .zero)
        self.minValue = minValue
        self.maxValue = maxValue
        self.doubleValue = value
        self.isContinuous = true
        self.target = self
        self.action = #selector(changed)
    }

    @objc private func changed() { onChange?(doubleValue) }
}

// MARK: - Event tap health

/// Keeps the event tap working. Two things can quietly break it, and neither tells the user —
/// the wheel just goes back to jumping a notch at a time:
///   - macOS switches the tap off when a callback runs too long or the user forces input
///     through. It says so with a tapDisabled event, so the tap can be switched back on.
///   - After sleep, a user switch or a long run, a tap can stop receiving events while it
///     still reports itself enabled. Nothing announces that, so it has to be noticed.
/// For the second case a global NSEvent monitor acts as a witness: it gets mouse events
/// after the tap has had its turn. If the witness keeps seeing events the tap never saw,
/// the tap is dead and gets rebuilt. Everything here runs on the main thread, like the tap.
final class TapHealth {
    /// Throw the tap away and create a new one.
    var rebuild: (() -> Void)?

    /// Last time the tap callback ran.
    private var lastSeen = CACurrentMediaTime()
    /// Recent times macOS switched the tap off, to tell a one-off from a loop.
    private var offTimes: [Double] = []
    private var reenablePending = false
    /// Events the witness saw in a row that the tap did not.
    private var misses = 0
    private var lastRebuild = 0.0
    private var witness: Any?
    private var wakeObservers: [NSObjectProtocol] = []

    func start() {
        witness = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel, .otherMouseDown, .otherMouseUp]) {
            [weak self] e in self?.witnessed(e)
        }
        // Waking up and coming back to this user session are when taps die most often:
        // rebuild straight away rather than wait to notice.
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            wakeObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.rebuildNow()
            })
        }
    }

    /// The tap callback ran. Call this first thing in the callback.
    func sawEvent() {
        lastSeen = CACurrentMediaTime()
        misses = 0
    }

    /// macOS switched the tap off. Switch it back on at once, unless it keeps happening:
    /// then hold off a little longer each time instead of fighting the system in a loop.
    func switchedOff(reenable: @escaping () -> Void) {
        let now = CACurrentMediaTime()
        offTimes = offTimes.filter { now - $0 < 30 } + [now]
        // Up to 5 in 30 s: right away. After that 2, 4, 8, 16, then 30 s.
        let extra = offTimes.count - 5
        let delay = extra <= 0 ? 0 : min(30, pow(2, Double(extra)))
        if delay == 0 { reenable(); return }
        guard !reenablePending else { return }
        reenablePending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.reenablePending = false
            self?.lastSeen = CACurrentMediaTime() // the gap was ours, not a dead tap
            reenable()
        }
    }

    private func witnessed(_ e: NSEvent) {
        // While a re-enable is pending the tap is off on purpose.
        guard !reenablePending else { return }
        // A live tap ran on this event a moment ago, before the witness got it.
        let now = CACurrentMediaTime()
        guard now - lastSeen > 1 else { return }
        misses += 1
        // Three in a row, so one odd event cannot trigger it; and at most every 10 s,
        // so a tap that cannot be fixed is not rebuilt over and over.
        if misses >= 3, now - lastRebuild >= 10 { rebuildNow() }
    }

    private func rebuildNow() {
        misses = 0
        lastRebuild = CACurrentMediaTime()
        lastSeen = lastRebuild
        rebuild?()
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let scroller = SmoothScroller()
    private let ctrlArrows = CtrlArrows()
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private let tapHealth = TapHealth()
    /// Side buttons whose mouse-down we swallowed, so the matching mouse-up is swallowed too.
    private var swallowedButtons = Set<Int64>()
    /// Time of the last plain middle click, to detect a double middle click.
    private var lastMiddleClick = 0.0
    private var permissionTimer: Timer?
    private var statusItem: NSStatusItem!
    private let battery = BatteryMonitor()
    /// Menu line showing the mouse battery; updated in place when the level changes.
    private var batteryItem: NSMenuItem?

    func applicationDidFinishLaunching(_ note: Notification) {
        // Only one instance (e.g. build/ copy and ~/Applications copy both opened).
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0 != NSRunningApplication.current }
        if !others.isEmpty { NSApp.terminate(nil); return }

        Settings.register()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        if !installTap() { waitForPermission() }
        tapHealth.rebuild = { [weak self] in self?.rebuildTap() }
        tapHealth.start()
        // Build the menu after the tap attempt so the icon reflects whether it succeeded.
        rebuildMenu()

        battery.onChange = { [weak self] in self?.updateBattery() }
        if Settings.showBattery { battery.start() }
    }

    // MARK: Event tap

    private func installTap() -> Bool {
        guard tap == nil else { return true }
        let mask = [CGEventType.scrollWheel, .otherMouseDown, .otherMouseUp]
            .reduce(CGEventMask(0)) { $0 | CGEventMask(1) << $1.rawValue }
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            let me = Unmanaged<AppDelegate>.fromOpaque(refcon!).takeUnretainedValue()
            return me.handle(type: type, event: event)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: mask,
                                           callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            return false
        }
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        tap = port
        tapSource = src
        return true
    }

    /// Retry every second until the user grants Accessibility.
    private func waitForPermission() {
        guard permissionTimer == nil else { return }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            guard let self, self.installTap() else { return }
            t.invalidate()
            self.permissionTimer = nil
            self.rebuildMenu()
        }
    }

    /// Replace the tap with a fresh one (see TapHealth).
    private func rebuildTap() {
        // Without a tap there is nothing to repair; the permission timer is on it.
        guard let old = tap else { return }
        CGEvent.tapEnable(tap: old, enable: false)
        CFMachPortInvalidate(old)
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        tap = nil
        tapSource = nil
        // Clicks may have gone missing while the tap was dead: a mouse-up we never saw would
        // leave its button marked as swallowed and eat the next, unrelated mouse-up.
        swallowedButtons.removeAll()
        lastMiddleClick = 0
        if !installTap() { waitForPermission() } // e.g. Accessibility was switched off meanwhile
        rebuildMenu()
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            tapHealth.switchedOff { [weak self] in
                if let tap = self?.tap { CGEvent.tapEnable(tap: tap, enable: true) }
            }
            return pass
        }
        tapHealth.sawEvent()
        // Events we posted ourselves (smooth scroll frames, replayed clicks) go straight through.
        if event.getIntegerValueField(.eventSourceUserData) == SmoothScroller.marker { return pass }
        if type == .otherMouseDown || type == .otherMouseUp {
            return handleSideButton(down: type == .otherMouseDown, event: event) ? nil : pass
        }
        guard type == .scrollWheel,
              // Trackpads and Magic Mouse already send continuous events — leave them alone.
              event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0
        else { return pass }

        let flags = event.flags
        if flags.contains(.maskControl), flags.intersection([.maskCommand, .maskAlternate, .maskShift]).isEmpty {
            // Ctrl + horizontal wheel (tilt / thumb wheel): switch desktop on the current display.
            // (Mission Control is on Ctrl + the side buttons, see handleSideButton.)
            let dx = tickAmount(event, .scrollWheelEventFixedPtDeltaAxis2, .scrollWheelEventDeltaAxis2)
            if dx != 0, Settings.ctrlSwitchSpaces {
                // Positive axis-2 delta = wheel pushed left.
                ctrlArrows.send((dx > 0) != Settings.spaceReverse ? .left : .right)
                return nil
            }
        }

        guard Settings.enabled else { return pass }
        // Cmd/Ctrl/Option + wheel is usually zoom or an app shortcut: pass through untouched.
        if !flags.intersection([.maskCommand, .maskControl, .maskAlternate]).isEmpty { return pass }

        var dy = tickAmount(event, .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventDeltaAxis1)
        var dx = tickAmount(event, .scrollWheelEventFixedPtDeltaAxis2, .scrollWheelEventDeltaAxis2)
        if dy == 0 && dx == 0 { return pass }
        if Settings.reverse { dy = -dy; dx = -dx }
        if flags.contains(.maskShift) && dx == 0 { dx = dy; dy = 0 } // Shift = horizontal

        if dy != 0 { scroller.addTick(axis: 0, amount: dy) }
        if dx != 0 { scroller.addTick(axis: 1, amount: dx) }
        return nil // swallow the original tick
    }

    /// Middle click (index 2) = double click to lock screen; button 4 (index 3) = Back, button 5 (index 4) = Forward;
    /// with Ctrl held those two buttons open Mission Control / App Windows instead.
    /// Returns true if the event should be swallowed.
    private func handleSideButton(down: Bool, event: CGEvent) -> Bool {
        let button = event.getIntegerValueField(.mouseEventButtonNumber)
        if button == 2 { return handleMiddleButton(down: down, event: event) }
        guard button == 3 || button == 4 else { return false }
        if !down { return swallowedButtons.remove(button) != nil }

        let flags = event.flags
        // Ctrl + side button: button 4 (back) = Mission Control, button 5 (forward) = App Windows.
        if flags.contains(.maskControl), flags.intersection([.maskCommand, .maskAlternate, .maskShift]).isEmpty {
            guard Settings.ctrlSideButtons else { return false }
            swallowedButtons.insert(button)
            ctrlArrows.send((button == 3) != Settings.spaceReverse ? .up : .down, immediate: true)
            return true
        }
        // With any other modifier held, leave the click to the app.
        guard flags.intersection([.maskCommand, .maskAlternate, .maskShift]).isEmpty else { return false }

        guard Settings.sideButtons,
              let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
              let keys = Settings.sideButtonApps[app],
              let key = button == 3 ? keys.back : keys.forward
        else { return false }

        swallowedButtons.insert(button)
        key.post()
        return true
    }

    /// A double middle click locks the screen. The first click reaches the app as usual (no
    /// delay); only the second one, within the system double-click interval, is swallowed.
    private func handleMiddleButton(down: Bool, event: CGEvent) -> Bool {
        if !down { return swallowedButtons.remove(2) != nil }
        // With a modifier held, leave the click to the app (e.g. Cmd+middle click).
        guard Settings.middleClickLock,
              event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift]).isEmpty
        else { return false }

        let now = CACurrentMediaTime()
        if now - lastMiddleClick <= NSEvent.doubleClickInterval {
            lastMiddleClick = 0 // a third click starts a new pair
            swallowedButtons.insert(2)
            lockScreen()
            return true
        }
        lastMiddleClick = now
        return false
    }

    /// Normalises a wheel event to ±1 per notch; hi-res wheels give fractions.
    private func tickAmount(_ e: CGEvent, _ fixed: CGEventField, _ lines: CGEventField) -> Double {
        var v = e.getDoubleValueField(fixed)
        if v == 0 { v = Double(e.getIntegerValueField(lines)) }
        if v == 0 { return 0 }
        return v > 0 ? min(v, 1) : max(v, -1)
    }

    // MARK: Menu bar

    private func rebuildMenu() {
        let icon = tap == nil ? "exclamationmark.triangle" : (Settings.enabled ? "computermouse.fill" : "computermouse")
        statusItem.button?.image = NSImage(systemSymbolName: icon, accessibilityDescription: "SmoothWheel")

        let menu = NSMenu()
        if tap == nil {
            menu.addItem(withTitle: tr("Cần cấp quyền Accessibility…", "Grant Accessibility permission…"),
                         action: #selector(openAccessibility), keyEquivalent: "").target = self
            menu.addItem(.separator())
        }
        let batteryLine = menu.addItem(withTitle: "", action: nil, keyEquivalent: "")
        batteryLine.target = self
        batteryItem = batteryLine
        updateBattery()
        addToggle(menu, tr("Bật smooth scroll", "Smooth scrolling"), Settings.enabled, #selector(toggleEnabled))
        addToggle(menu, tr("Đảo chiều cuộn (chỉ chuột)", "Reverse scroll direction (mouse only)"),
                  Settings.reverse, #selector(toggleReverse))

        menu.addItem(.separator())
        let notch = tr("px/nấc", "px/notch")
        for (axis, header) in [(0, tr("Cuộn dọc", "Vertical scrolling")),
                               (1, tr("Cuộn ngang", "Horizontal scrolling"))] {
            menu.addItem(withTitle: header, action: nil, keyEquivalent: "").isEnabled = false
            addSlider(menu, tr("Tốc độ", "Speed"), value: Settings.stepPixels(axis), range: 10...300,
                      format: { "\(Int($0)) \(notch)" }) { Settings.setStepPixels($0.rounded(), axis) }
            addSlider(menu, tr("Độ mượt", "Smoothness"), value: Settings.smoothness(axis) * 1000, range: 10...350,
                      format: { "\(Int($0)) ms" }) { Settings.setSmoothness(($0 / 5).rounded() * 5 / 1000, axis) }
        }
        menu.addItem(withTitle: tr("Đặt lại tốc độ & độ mượt", "Reset speed & smoothness"),
                     action: #selector(resetScrollFeel), keyEquivalent: "").target = self

        menu.addItem(.separator())
        addToggle(menu, tr("Ctrl + cuộn ngang: chuyển desktop", "Ctrl + horizontal scroll: switch desktops"),
                  Settings.ctrlSwitchSpaces, #selector(toggleSpaces))
        addToggle(menu, tr("Ctrl + nút sườn chuột: Mission Control / App Windows", "Ctrl + mouse side buttons: Mission Control / App Windows"),
                  Settings.ctrlSideButtons, #selector(toggleCtrlSideButtons))
        addToggle(menu, tr("Đảo chiều Ctrl + cuộn / nút sườn", "Reverse Ctrl + scroll / side button direction"),
                  Settings.spaceReverse, #selector(toggleSpaceReverse))
        addToggle(menu, tr("Nút hông: Back/Forward cho Safari, Finder, Telegram",
                           "Side buttons: Back/Forward in Safari, Finder, Telegram"),
                  Settings.sideButtons, #selector(toggleSideButtons))
        addToggle(menu, tr("Click giữa 2 lần: khoá màn hình", "Double middle click: lock screen"),
                  Settings.middleClickLock, #selector(toggleMiddleClickLock))
        addToggle(menu, tr("Hiện % pin chuột trên thanh menu", "Show mouse battery in menu bar"),
                  Settings.showBattery, #selector(toggleShowBattery))

        menu.addItem(.separator())
        // Language names stay in their own language so either is recognisable.
        let languages = NSMenu()
        for (code, name) in [("vi", "Tiếng Việt"), ("en", "English")] {
            let item = languages.addItem(withTitle: name, action: #selector(setLanguage(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = code
            item.state = Settings.language == code ? .on : .off
        }
        menu.addItem(withTitle: tr("Ngôn ngữ", "Language"), action: nil, keyEquivalent: "").submenu = languages
        addToggle(menu, tr("Mở cùng macOS", "Open at login"), SMAppService.mainApp.status == .enabled,
                  #selector(toggleLoginItem))
        menu.addItem(withTitle: tr("Giới thiệu SmoothWheel", "About SmoothWheel"),
                     action: #selector(showAbout), keyEquivalent: "").target = self
        menu.addItem(withTitle: tr("Thoát", "Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
    }

    private func addToggle(_ menu: NSMenu, _ title: String, _ on: Bool, _ action: Selector) {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = on ? .on : .off
    }

    /// A labelled slider embedded in the menu; changes apply live while dragging.
    private func addSlider(_ menu: NSMenu, _ title: String, value: Double, range: ClosedRange<Double>,
                           format: @escaping (Double) -> String, onChange: @escaping (Double) -> Void) {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 46))
        let label = NSTextField(labelWithString: "\(title): \(format(value))")
        label.font = .menuFont(ofSize: 0)
        label.frame = NSRect(x: 20, y: 24, width: 250, height: 18)
        let slider = MenuSlider(value: value, minValue: range.lowerBound, maxValue: range.upperBound)
        slider.frame = NSRect(x: 18, y: 2, width: 244, height: 22)
        slider.onChange = { v in
            label.stringValue = "\(title): \(format(v))"
            onChange(v)
        }
        view.addSubview(label)
        view.addSubview(slider)
        let item = NSMenuItem()
        item.view = view
        menu.addItem(item)
    }

    @objc private func toggleEnabled() { Settings.enabled.toggle(); rebuildMenu() }
    @objc private func toggleReverse() { Settings.reverse.toggle(); rebuildMenu() }
    @objc private func toggleSpaces() { Settings.ctrlSwitchSpaces.toggle(); rebuildMenu() }
    @objc private func toggleCtrlSideButtons() { Settings.ctrlSideButtons.toggle(); rebuildMenu() }
    @objc private func toggleSpaceReverse() { Settings.spaceReverse.toggle(); rebuildMenu() }
    @objc private func toggleSideButtons() { Settings.sideButtons.toggle(); rebuildMenu() }
    @objc private func toggleMiddleClickLock() { Settings.middleClickLock.toggle(); rebuildMenu() }

    @objc private func toggleShowBattery() {
        Settings.showBattery.toggle()
        if Settings.showBattery { battery.start() } else { battery.stop() }
        rebuildMenu()
    }

    /// Shows the battery % next to the menu bar icon and in the first menu line.
    private func updateBattery() {
        let reading = Settings.showBattery ? battery.reading : nil
        statusItem.button?.imagePosition = .imageLeft
        statusItem.button?.title = reading.map { " \($0.percent)%" } ?? ""

        guard let item = batteryItem else { return }
        // The menu auto-enables items, so the line is greyed out by having no action;
        // it is only clickable when Bluetooth permission is what's missing.
        if let reading {
            item.title = tr("Pin chuột", "Mouse battery") + ": \(reading.name) – \(reading.percent)%"
            item.action = nil
        } else {
            item.title = tr("Cho phép Bluetooth để đọc pin chuột…", "Allow Bluetooth to read mouse battery…")
            item.action = #selector(openBluetoothPrivacy)
        }
        item.isHidden = reading == nil && !(Settings.showBattery && battery.bluetoothDenied)
    }

    @objc private func openBluetoothPrivacy() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")!)
    }
    @objc private func setLanguage(_ s: NSMenuItem) { Settings.language = s.representedObject as! String; rebuildMenu() }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(string: tr("Tác giả: chillboizz", "Author: chillboizz")),
        ])
    }
    @objc private func resetScrollFeel() {
        Settings.resetScrollFeel()
        rebuildMenu()
    }

    @objc private func toggleLoginItem() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            NSAlert(error: error).runModal()
        }
        rebuildMenu()
    }

    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
