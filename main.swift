import AppKit
import QuartzCore
import ServiceManagement

// MARK: - System stats

struct CPUSample { var user: UInt32; var system: UInt32; var idle: UInt32; var nice: UInt32 }

final class Stats {
    private let host = mach_host_self()
    private var last: CPUSample?

    private(set) var cpuUser = 0.0      // 0...1
    private(set) var cpuSystem = 0.0    // 0...1
    var cpu: Double { min(1, cpuUser + cpuSystem) }

    private(set) var memUsed: UInt64 = 0
    let memTotal = ProcessInfo.processInfo.physicalMemory
    var mem: Double { memTotal == 0 ? 0 : Double(memUsed) / Double(memTotal) }

    private(set) var diskTotal: Int64 = 0
    private(set) var diskFree: Int64 = 0
    var disk: Double { diskTotal == 0 ? 0 : Double(diskTotal - diskFree) / Double(diskTotal) }

    private func readCPU() -> CPUSample? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard r == KERN_SUCCESS else { return nil }
        return CPUSample(user: info.cpu_ticks.0, system: info.cpu_ticks.1, idle: info.cpu_ticks.2, nice: info.cpu_ticks.3)
    }

    func updateCPU() {
        guard let now = readCPU() else { return }
        defer { last = now }
        guard let old = last else { return }
        let user = Double(now.user &- old.user) + Double(now.nice &- old.nice)
        let system = Double(now.system &- old.system)
        let idle = Double(now.idle &- old.idle)
        let total = user + system + idle
        guard total > 0 else { return }
        cpuUser = user / total
        cpuSystem = system / total
    }

    func updateMemory() {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard r == KERN_SUCCESS else { return }
        // Same definition Activity Monitor uses for "Memory Used": app + wired + compressed.
        let app = UInt64(info.internal_page_count) &- UInt64(info.purgeable_count)
        let pages = app + UInt64(info.wire_count) + UInt64(info.compressor_page_count)
        memUsed = min(memTotal, pages * UInt64(vm_kernel_page_size))
    }

    func updateDisk() {
        let url = URL(fileURLWithPath: "/")
        guard let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
              let total = v.volumeTotalCapacity, let free = v.volumeAvailableCapacityForImportantUsage else { return }
        diskTotal = Int64(total)
        diskFree = free
    }
}

// MARK: - Animated rabbit (drawn in code, template image so it follows the menu bar colour)

enum Rabbit {
    static let size = NSSize(width: 30, height: 20)
    static let frameCount = 24

    /// Pre-rendered frames in a fixed colour, for a Core Animation layer.
    static func frames(color: NSColor) -> [CGImage] {
        let scale: CGFloat = 3
        return (0..<frameCount).compactMap { i in
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale),
                                             pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
                                             samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                  let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = ctx
            let tf = NSAffineTransform()
            tf.scale(by: scale)
            tf.concat()
            draw(phase: CGFloat(i) / CGFloat(frameCount), color: color)
            NSGraphicsContext.restoreGraphicsState()
            return rep.cgImage
        }
    }

    /// Key poses of one bounding stride, in the order a real rabbit goes through them:
    /// crouch on the hind feet -> hind legs push off -> stretched flight (front legs reaching, hind legs
    /// trailing) -> front paws land -> body folds while the hind feet swing forward past the front paws
    /// -> hind feet land. Feet on the ground slide backwards, as if on a treadmill.
    private struct Pose {
        var lift: CGFloat      // body height above its lowest position
        var tilt: CGFloat      // degrees; positive = nose up
        var ext: CGFloat       // +1 body stretched long, -1 bunched up with the back arched
        var hx: CGFloat        // hind hock: x relative to the hip
        var hh: CGFloat        //            height above the ground
        var fx: CGFloat        // front paw: x relative to the shoulder
        var fh: CGFloat        //            height above the ground
        var ear: CGFloat       // degrees the ears lean back
        var toe: CGFloat       // 0 = hind foot flat and pointing forward, 1 = trailing behind in the air

        var values: [CGFloat] { [lift, tilt, ext, hx, hh, fx, fh, ear, toe] }
        init(lift: CGFloat, tilt: CGFloat, ext: CGFloat, hx: CGFloat, hh: CGFloat, fx: CGFloat, fh: CGFloat, ear: CGFloat, toe: CGFloat) {
            self.lift = lift; self.tilt = tilt; self.ext = ext; self.hx = hx; self.hh = hh
            self.fx = fx; self.fh = fh; self.ear = ear; self.toe = toe
        }
        init(_ v: [CGFloat]) {
            self.init(lift: v[0], tilt: v[1], ext: v[2], hx: v[3], hh: max(0, v[4]), fx: v[5], fh: max(0, v[6]),
                      ear: v[7], toe: min(1, max(0, v[8])))
        }
    }
    private static let keys: [(t: CGFloat, pose: Pose)] = [
        (0.00, Pose(lift: 0.0, tilt: 4, ext: -1.0, hx: 3.5, hh: 0, fx: 0.5, fh: 1.5, ear: 40, toe: 0)),     // crouch
        (0.17, Pose(lift: 1.0, tilt: 14, ext: 0.3, hx: -3.0, hh: 0, fx: 3.0, fh: 3.2, ear: 55, toe: 0)),    // push-off
        (0.38, Pose(lift: 2.6, tilt: 2, ext: 1.0, hx: -5.5, hh: 5.0, fx: 4.5, fh: 2.5, ear: 80, toe: 1)),   // stretched flight
        (0.58, Pose(lift: 1.2, tilt: -12, ext: 0.4, hx: -4.5, hh: 4.0, fx: 2.5, fh: 0, ear: 70, toe: 1)),   // front paws land
        (0.78, Pose(lift: 1.0, tilt: -8, ext: -0.8, hx: 2.0, hh: 2.2, fx: -1.5, fh: 0, ear: 50, toe: 0.4)), // hind feet swing through
        (0.92, Pose(lift: 0.3, tilt: -1, ext: -1.0, hx: 4.8, hh: 0, fx: -0.5, fh: 0.8, ear: 40, toe: 0)),   // hind feet land
    ]
    /// Smooth periodic curve through the key poses (cubic Hermite, Catmull-Rom tangents), so the motion
    /// flows through each key pose instead of stopping at it.
    private static func pose(at time: CGFloat) -> Pose {
        let t = time - floor(time)
        let n = keys.count
        func key(_ i: Int) -> (t: CGFloat, v: [CGFloat]) {
            let k = keys[((i % n) + n) % n]
            return (k.t + CGFloat(Int(floor(Double(i) / Double(n)))), k.pose.values)
        }
        var i = 0
        while i + 1 < n && keys[i + 1].t <= t { i += 1 }
        let p0 = key(i - 1), p1 = key(i), p2 = key(i + 1), p3 = key(i + 2)
        let h = p2.t - p1.t, k = (t - p1.t) / h
        let k2 = k * k, k3 = k2 * k
        let out = (0..<p1.v.count).map { j -> CGFloat in
            let m1 = (p2.v[j] - p0.v[j]) / (p2.t - p0.t) * h
            let m2 = (p3.v[j] - p1.v[j]) / (p3.t - p1.t) * h
            return (2 * k3 - 3 * k2 + 1) * p1.v[j] + (k3 - 2 * k2 + k) * m1 + (-2 * k3 + 3 * k2) * p2.v[j] + (k3 - k2) * m2
        }
        return Pose(out)
    }

    /// Middle joint of a two-bone leg from `root` to `target`; also returns the target pulled back within reach.
    private static func joint(_ root: NSPoint, _ target: NSPoint, _ l1: CGFloat, _ l2: CGFloat, forward: Bool) -> (NSPoint, NSPoint) {
        var dx = target.x - root.x, dy = target.y - root.y
        var d = max(0.01, hypot(dx, dy))
        let reach = l1 + l2 - 0.02
        if d > reach { dx *= reach / d; dy *= reach / d; d = reach }
        d = max(d, abs(l1 - l2) + 0.02)
        let ux = dx / max(0.01, hypot(dx, dy)), uy = dy / max(0.01, hypot(dx, dy))
        let a = (l1 * l1 - l2 * l2 + d * d) / (2 * d)
        let h = sqrt(max(0, l1 * l1 - a * a))
        let p1 = NSPoint(x: root.x + a * ux - h * uy, y: root.y + a * uy + h * ux)
        let p2 = NSPoint(x: root.x + a * ux + h * uy, y: root.y + a * uy - h * ux)
        let mid = (p1.x > p2.x) == forward ? p1 : p2
        return (mid, NSPoint(x: root.x + dx, y: root.y + dy))
    }

    static func draw(phase t: CGFloat, color: NSColor = .black, eye: NSColor? = nil) {
        let q = pose(at: t)
        let ground: CGFloat = 1.3
        let c = NSPoint(x: 14, y: 7.2 + q.lift)   // body centre
        let rad = q.tilt * .pi / 180
        func pt(_ dx: CGFloat, _ dy: CGFloat) -> NSPoint {
            NSPoint(x: c.x + dx * cos(rad) - dy * sin(rad), y: c.y + dx * sin(rad) + dy * cos(rad))
        }
        func oval(at o: NSPoint, rx: CGFloat, ry: CGFloat, angle: CGFloat) {
            let path = NSBezierPath(ovalIn: NSRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2))
            var tf = AffineTransform(translationByX: o.x, byY: o.y)
            tf.rotate(byDegrees: angle)
            path.transform(using: tf)
            path.fill()
        }
        color.set()

        // legs: the far pair runs a touch behind the near pair, so all four read separately
        let legs = NSBezierPath()
        legs.lineWidth = 1.5
        legs.lineCapStyle = .round
        legs.lineJoinStyle = .round
        let hip = pt(-3.4, -2.0), shoulder = pt(3.9, -2.4)
        for lag in [CGFloat(0), 0.05] {
            let l = lag == 0 ? q : pose(at: t - lag)
            // hind leg: hip -> knee (bends forward) -> hock -> long foot
            let (knee, hock) = joint(hip, NSPoint(x: hip.x + l.hx, y: ground + l.hh), 3.2, 3.4, forward: true)
            legs.move(to: hip)
            legs.line(to: knee)
            legs.line(to: hock)
            legs.line(to: NSPoint(x: hock.x + 1.5 - 2.9 * l.toe, y: hock.y - 0.7 * l.toe))
            // front leg: shoulder -> elbow (bends back) -> paw
            let (elbow, paw) = joint(shoulder, NSPoint(x: shoulder.x + l.fx, y: ground + l.fh), 2.4, 2.6, forward: false)
            legs.move(to: shoulder)
            legs.line(to: elbow)
            legs.line(to: paw)
        }
        legs.stroke()

        // body: long and flat in flight, short with an arched back when the hind feet come through
        let rx = 5.9 + 0.9 * q.ext, ry = 4.1 - 0.5 * q.ext
        oval(at: c, rx: rx, ry: ry, angle: q.tilt)
        oval(at: pt(-3.2, -0.9 + max(0, -q.ext) * 0.8), rx: 3.4, ry: 3.2, angle: q.tilt)   // haunch
        oval(at: pt(-rx - 0.4, 1.4), rx: 1.5, ry: 1.5, angle: 0)                            // tail

        // head and ears (ears lie back in flight)
        let head = pt(rx + 0.4, 2.0)
        oval(at: head, rx: 3.2, ry: 3.0, angle: q.tilt)
        for (dx, off) in [(CGFloat(-1.6), CGFloat(-8)), (CGFloat(0.2), CGFloat(10))] {
            let a = q.ear + off
            let r = a * .pi / 180
            oval(at: NSPoint(x: head.x + dx - sin(r) * 2.3, y: head.y + 1.5 + cos(r) * 2.3), rx: 1.1, ry: 2.4, angle: a)
        }

        // eye: painted in the given colour, otherwise punched out so the menu bar shows through
        if let eye {
            eye.set()
            oval(at: NSPoint(x: head.x + 1.3, y: head.y + 0.7), rx: 0.75, ry: 0.75, angle: 0)
        } else if let ctx = NSGraphicsContext.current {
            ctx.saveGraphicsState()
            ctx.compositingOperation = .destinationOut
            oval(at: NSPoint(x: head.x + 1.3, y: head.y + 0.7), rx: 0.75, ry: 0.75, angle: 0)
            ctx.restoreGraphicsState()
        }
    }

    /// Writes the 1024 px app icon (white rabbit in mid-leap on a rounded blue tile) as a PNG.
    static func writeIcon(to path: String) {
        let n = 1024
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
        NSGradient(starting: NSColor(srgbRed: 0.33, green: 0.62, blue: 0.96, alpha: 1),
                   ending: NSColor(srgbRed: 0.16, green: 0.33, blue: 0.72, alpha: 1))?.draw(in: tile, angle: -90)
        let tf = NSAffineTransform()
        tf.translateX(by: 512 - 15 * 23, yBy: 512 - 9.5 * 23)
        tf.scale(by: 23)
        tf.concat()
        draw(phase: 0.36, color: .white, eye: NSColor(srgbRed: 0.2, green: 0.42, blue: 0.82, alpha: 1))
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    /// Writes all frames side by side to a PNG (used only to check the artwork).
    static func writeSheet(to path: String, scale: CGFloat = 8) {
        let w = Int(size.width * scale) * frameCount, h = Int(size.height * scale)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: w, height: h).fill()
        for i in 0..<frameCount {
            let tf = NSAffineTransform()
            tf.translateX(by: CGFloat(i) * size.width * scale, yBy: 0)
            tf.scale(by: scale)
            ctx.saveGraphicsState()
            tf.concat()
            draw(phase: CGFloat(i) / CGFloat(frameCount))
            ctx.restoreGraphicsState()
        }
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

// MARK: - Indicator strip (template image: small label over a bold value, groups split by dividers)

enum Indicators {
    static let height: CGFloat = 22
    private static let labelAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 7.5, weight: .bold), .kern: 0.6,
        .foregroundColor: NSColor(white: 0, alpha: 0.62)]
    private static let valueAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold),
        .foregroundColor: NSColor.black]

    /// `leading` is empty space kept on the left for the rabbit layer.
    static func image(_ entries: [(label: String, value: String)], leading: CGFloat) -> NSImage {
        let pad: CGFloat = 7
        let valueWidth = ceil(("100%" as NSString).size(withAttributes: valueAttrs).width)   // fixed, so nothing jitters
        let widths = entries.map { max(valueWidth, ceil(($0.label as NSString).size(withAttributes: labelAttrs).width)) }
        let total = leading + widths.reduce(0) { $0 + $1 + pad * 2 + 1 } - (entries.isEmpty ? 0 : pad - 1)
        let image = NSImage(size: NSSize(width: total, height: height), flipped: false) { _ in
            var x = leading
            for (entry, w) in zip(entries, widths) {
                NSColor(white: 0, alpha: 0.3).setFill()
                NSRect(x: x, y: 4, width: 1, height: 14).fill()
                x += 1 + pad
                let label = entry.label as NSString, value = entry.value as NSString
                let lw = label.size(withAttributes: labelAttrs).width, vw = value.size(withAttributes: valueAttrs).width
                label.draw(at: NSPoint(x: x + (w - lw) / 2, y: 12.5), withAttributes: labelAttrs)
                value.draw(at: NSPoint(x: x + (w - vw) / 2, y: -0.5), withAttributes: valueAttrs)
                x += w + pad
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let stats = Stats()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    // The rabbit is a Core Animation layer: the window server plays the frames, so the app
    // itself does no work per frame (redrawing the status button for each frame is expensive).
    private let rabbit = CALayer()
    private var appearanceObservation: NSKeyValueObservation?
    private var lastTitle: String?
    private var smoothedCPU = 0.0
    private var framesAreDark: Bool?
    private var tick = 0

    private let cpuItem = NSMenuItem(title: "CPU", action: #selector(openActivityMonitor), keyEquivalent: "")
    private let memItem = NSMenuItem(title: "메모리", action: #selector(openActivityMonitor), keyEquivalent: "")
    private let diskItem = NSMenuItem(title: "디스크", action: #selector(openActivityMonitor), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "로그인 시 자동 실행", action: #selector(toggleLogin), keyEquivalent: "")
    private var showItems: [String: NSMenuItem] = [:]

    private let defaults = UserDefaults.standard
    private let showKeys = [("showCPU", "CPU"), ("showMem", "메모리"), ("showDisk", "디스크")]

    func applicationDidFinishLaunching(_ note: Notification) {
        defaults.register(defaults: ["showCPU": true, "showMem": true, "showDisk": true])

        if let button = item.button {
            button.imagePosition = .imageOnly
            button.wantsLayer = true
            rabbit.contentsGravity = .resizeAspect
            rabbit.actions = ["contents": NSNull(), "position": NSNull(), "bounds": NSNull()]
            button.layer?.addSublayer(rabbit)
            appearanceObservation = button.observe(\.effectiveAppearance) { [weak self] _, _ in
                DispatchQueue.main.async { self?.startAnimation() }
            }
            startAnimation()
        }

        let menu = NSMenu()
        for i in [cpuItem, memItem, diskItem] { i.target = self; menu.addItem(i) }
        menu.addItem(.separator())
        let header = NSMenuItem(title: "상단바에 표시", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        for (key, title) in showKeys {
            let i = NSMenuItem(title: title, action: #selector(toggleShow(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = key
            i.indentationLevel = 1
            showItems[key] = i
            menu.addItem(i)
        }
        menu.addItem(.separator())
        loginItem.target = self
        menu.addItem(loginItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "HopBar 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu

        stats.updateCPU()
        refresh()
        // `--interval <seconds>` exists only to stress-test for memory growth.
        var interval = 2.0
        if let i = CommandLine.arguments.firstIndex(of: "--interval"), i + 1 < CommandLine.arguments.count,
           let v = Double(CommandLine.arguments[i + 1]), v > 0 { interval = v }
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            autoreleasepool { self?.refresh() }   // free each refresh's temporaries immediately
        }
        t.tolerance = interval * 0.15
        RunLoop.main.add(t, forMode: .common)
    }

    private func refresh() {
        stats.updateCPU()
        stats.updateMemory()
        if tick % 15 == 0 { stats.updateDisk() }   // disk changes slowly: every 30 s
        tick += 1

        let pct = { (v: Double) in "\(Int((v * 100).rounded()))%" }
        var parts: [(label: String, value: String)] = []
        if defaults.bool(forKey: "showCPU") { parts.append(("CPU", pct(stats.cpu))) }
        if defaults.bool(forKey: "showMem") { parts.append(("MEM", pct(stats.mem))) }
        if defaults.bool(forKey: "showDisk") { parts.append(("SSD", pct(stats.disk))) }
        let title = parts.map { $0.label + $0.value }.joined(separator: "|")
        if title != lastTitle {   // every change redraws the button, so only when needed
            lastTitle = title
            item.button?.image = Indicators.image(parts, leading: Rabbit.size.width + 5)
        }
        layoutRabbit()

        let gb = { (b: Double) in String(format: "%.1f GB", b / 1_073_741_824) }
        let dgb = { (b: Int64) in String(format: "%.0f GB", Double(b) / 1_000_000_000) }
        cpuItem.title = "CPU  \(pct(stats.cpu))   (사용자 \(pct(stats.cpuUser)) · 시스템 \(pct(stats.cpuSystem)))"
        memItem.title = "메모리  \(pct(stats.mem))   (\(gb(Double(stats.memUsed))) / \(gb(Double(stats.memTotal))))"
        diskItem.title = "디스크  \(pct(stats.disk))   (여유 \(dgb(stats.diskFree)) / 전체 \(dgb(stats.diskTotal)))"
        for (key, _) in showKeys { showItems[key]?.state = defaults.bool(forKey: key) ? .on : .off }
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off

        // Running speed follows CPU load: one stride every 1.2 s when idle, up to 4x faster at full load.
        // Changing the layer's speed this way keeps the animation at its current frame.
        // The CPU reading is smoothed and small changes are ignored, so the pace drifts instead of lurching.
        smoothedCPU += (stats.cpu - smoothedCPU) * 0.35
        let speed = Float(1 + 3 * smoothedCPU)
        if abs(speed - rabbit.speed) > 0.12 {
            let now = CACurrentMediaTime()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            rabbit.timeOffset = rabbit.convertTime(now, from: nil)
            rabbit.beginTime = now
            rabbit.speed = speed
            CATransaction.commit()
        }
    }

    private func layoutRabbit() {
        guard let button = item.button else { return }
        button.layoutSubtreeIfNeeded()
        let s = Rabbit.size
        let h = button.bounds.height
        let x = (button.cell as? NSButtonCell)?.imageRect(forBounds: button.bounds).minX ?? 4
        let frame = CGRect(x: x.rounded(), y: ((h - s.height) / 2).rounded(), width: s.width, height: s.height)
        let scale = button.window?.backingScaleFactor ?? 2
        guard frame != rabbit.frame || scale != rabbit.contentsScale else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rabbit.contentsScale = scale
        rabbit.frame = frame
        CATransaction.commit()
    }

    private func startAnimation() {
        guard let button = item.button else { return }
        let dark = button.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        guard dark != framesAreDark else { return }   // restarting for no reason would make the rabbit jump
        let frames = Rabbit.frames(color: dark ? .white : NSColor(white: 0, alpha: 0.85))
        guard !frames.isEmpty else { return }
        framesAreDark = dark
        rabbit.contents = frames[0]
        let anim = CAKeyframeAnimation(keyPath: "contents")
        anim.values = frames
        anim.calculationMode = .discrete
        anim.duration = 1.2
        anim.repeatCount = .infinity
        anim.isRemovedOnCompletion = false
        rabbit.add(anim, forKey: "hop")
        layoutRabbit()
    }

    @objc private func toggleShow(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        defaults.set(!defaults.bool(forKey: key), forKey: key)
        refresh()
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            let alert = NSAlert()
            alert.messageText = "로그인 항목을 변경하지 못했습니다"
            alert.informativeText = error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
        refresh()
    }

    @objc private func openActivityMonitor() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
    }
}

// Command-line helpers (the normal app takes no arguments).
if CommandLine.arguments.count == 3 {
    let value = CommandLine.arguments[2]
    switch CommandLine.arguments[1] {
    case "--sheet": Rabbit.writeSheet(to: value); exit(0)
    case "--icon": Rabbit.writeIcon(to: value); exit(0)
    case "--login":   // HopBar --login on|off|status
        do {
            if value == "on" { try SMAppService.mainApp.register() }
            if value == "off" { try SMAppService.mainApp.unregister() }
        } catch {
            FileHandle.standardError.write("login item error: \(error.localizedDescription)\n".data(using: .utf8)!)
            exit(1)
        }
        FileHandle.standardOutput.write("login item status: \(SMAppService.mainApp.status.rawValue) (1 = enabled)\n".data(using: .utf8)!)
        exit(0)
    default: break
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
