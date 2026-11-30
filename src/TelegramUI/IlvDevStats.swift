// ilvtg — developer statistics: a small floating panel with the app's memory, CPU load, frame
// rate, thermal state and battery, updated every second. Settings → ilvtg → Other. Drag it to
// move it, tap it to switch between the short and the full view. Installed from the AppDelegate
// (edit "panic-shake").
// Copied into submodules/TelegramUI/Sources/Ilv/ by ci/prepare.py.

import Foundation
import UIKit
import Darwin
import os
import TelegramCore

/// Memory the app uses as iOS counts it (the number the system kills apps by), in bytes.
private func ilvMemoryFootprint() -> UInt64 {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &info) { pointer -> kern_return_t in
        return pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { reboundPointer -> kern_return_t in
            return task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), reboundPointer, &count)
        }
    }
    return result == KERN_SUCCESS ? UInt64(info.phys_footprint) : 0
}

/// CPU load of all the app's threads (100% = one core fully busy) and the number of threads.
private func ilvCpuUsage() -> (Double, Int) {
    var threadList: thread_act_array_t?
    var threadCount: mach_msg_type_number_t = 0
    guard task_threads(mach_task_self_, &threadList, &threadCount) == KERN_SUCCESS, let threads = threadList else {
        return (0.0, 0)
    }
    var total = 0.0
    for index in 0 ..< Int(threadCount) {
        var info = thread_basic_info()
        var infoCount = mach_msg_type_number_t(MemoryLayout<thread_basic_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer -> kern_return_t in
            return pointer.withMemoryRebound(to: integer_t.self, capacity: Int(infoCount)) { reboundPointer -> kern_return_t in
                return thread_info(threads[index], thread_flavor_t(THREAD_BASIC_INFO), reboundPointer, &infoCount)
            }
        }
        if result == KERN_SUCCESS && (info.flags & TH_FLAGS_IDLE) == 0 {
            total += Double(info.cpu_usage) / Double(TH_USAGE_SCALE) * 100.0
        }
    }
    let size = vm_size_t(Int(threadCount) * MemoryLayout<thread_t>.stride)
    vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: threads)), size)
    return (total, Int(threadCount))
}

private func ilvBytes(_ value: UInt64) -> String {
    let megabytes = Double(value) / 1048576.0
    if megabytes >= 1024.0 {
        return String(format: "%.2f ГБ", megabytes / 1024.0)
    }
    return String(format: "%.0f МБ", megabytes)
}

final class IlvDevStats: NSObject {
    static let shared = IlvDevStats()

    private var window: UIWindow?
    private let label = UILabel()
    private var timer: Timer?
    private var displayLink: CADisplayLink?
    private var frames = 0
    private var framesStart = CACurrentMediaTime()
    private var fps = 0.0
    private var expanded = true
    private var installed = false
    private let launchTime = Date()

    func install() {
        if self.installed {
            return
        }
        self.installed = true
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(self.settingsChanged), name: Notification.Name("ilvtg.settingsChanged"), object: nil)
        center.addObserver(self, selector: #selector(self.settingsChanged), name: UIApplication.didBecomeActiveNotification, object: nil)
        DispatchQueue.main.async {
            self.settingsChanged()
        }
    }

    @objc private func settingsChanged() {
        if IlvPrivacy.isEnabled(.developerStats) {
            self.show()
        } else {
            self.hide()
        }
    }

    private func show() {
        if self.window != nil {
            return
        }
        let window: UIWindow
        if let scene = UIApplication.shared.connectedScenes.first(where: { $0 is UIWindowScene }) as? UIWindowScene {
            window = UIWindow(windowScene: scene)
        } else {
            window = UIWindow(frame: UIScreen.main.bounds)
        }
        window.windowLevel = UIWindow.Level.statusBar + 1.0
        window.backgroundColor = .clear
        let controller = UIViewController()
        controller.view.backgroundColor = UIColor(white: 0.0, alpha: 0.72)
        controller.view.layer.cornerRadius = 12.0
        controller.view.layer.cornerCurve = .continuous
        controller.view.clipsToBounds = true
        self.label.numberOfLines = 0
        self.label.font = .monospacedSystemFont(ofSize: 11.0, weight: .medium)
        self.label.textColor = UIColor(red: 0.6, green: 1.0, blue: 0.6, alpha: 1.0)
        controller.view.addSubview(self.label)
        controller.view.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(self.panned(_:))))
        controller.view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.tapped)))
        window.rootViewController = controller
        let bounds = UIScreen.main.bounds
        window.frame = CGRect(x: 8.0, y: max(50.0, bounds.height * 0.12), width: 190.0, height: 120.0)
        window.isHidden = false
        self.window = window

        UIDevice.current.isBatteryMonitoringEnabled = true
        self.frames = 0
        self.framesStart = CACurrentMediaTime()
        let displayLink = CADisplayLink(target: self, selector: #selector(self.displayFrame(_:)))
        displayLink.add(to: .main, forMode: .common)
        self.displayLink = displayLink
        let timer = Timer(timeInterval: 1.0, target: self, selector: #selector(self.tick), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        self.tick()
    }

    private func hide() {
        self.timer?.invalidate()
        self.timer = nil
        self.displayLink?.invalidate()
        self.displayLink = nil
        self.window?.isHidden = true
        self.window = nil
    }

    @objc private func displayFrame(_ link: CADisplayLink) {
        self.frames += 1
        let now = CACurrentMediaTime()
        let elapsed = now - self.framesStart
        if elapsed >= 1.0 {
            self.fps = Double(self.frames) / elapsed
            self.frames = 0
            self.framesStart = now
        }
    }

    @objc private func tapped() {
        self.expanded = !self.expanded
        self.tick()
    }

    @objc private func panned(_ recognizer: UIPanGestureRecognizer) {
        guard let window = self.window else {
            return
        }
        let translation = recognizer.translation(in: window)
        var frame = window.frame
        frame.origin.x += translation.x
        frame.origin.y += translation.y
        let bounds = UIScreen.main.bounds
        frame.origin.x = min(max(0.0, frame.origin.x), bounds.width - frame.width)
        frame.origin.y = min(max(0.0, frame.origin.y), bounds.height - frame.height)
        window.frame = frame
        recognizer.setTranslation(.zero, in: window)
    }

    @objc private func tick() {
        guard let window = self.window else {
            return
        }
        let footprint = ilvMemoryFootprint()
        let (cpu, threads) = ilvCpuUsage()
        var lines: [String] = []
        lines.append(String(format: "ОЗУ  %@", ilvBytes(footprint)))
        lines.append(String(format: "ЦП   %.0f%%", cpu))
        lines.append(String(format: "FPS  %.0f", self.fps))
        if self.expanded {
            let available = UInt64(os_proc_available_memory())
            lines.append("Доступно  " + ilvBytes(available))
            lines.append("Всего ОЗУ " + ilvBytes(ProcessInfo.processInfo.physicalMemory))
            lines.append("Потоков   \(threads)  ядер \(ProcessInfo.processInfo.activeProcessorCount)")
            let thermal: String
            switch ProcessInfo.processInfo.thermalState {
            case .nominal:
                thermal = "норма"
            case .fair:
                thermal = "тёплый"
            case .serious:
                thermal = "горячий"
            case .critical:
                thermal = "перегрев"
            @unknown default:
                thermal = "?"
            }
            lines.append("Нагрев    " + thermal)
            let level = UIDevice.current.batteryLevel
            let battery = level < 0.0 ? "?" : "\(Int((level * 100.0).rounded()))%"
            let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled ? " эконом" : ""
            lines.append("Батарея   " + battery + lowPower)
            let uptime = Int(Date().timeIntervalSince(self.launchTime))
            lines.append(String(format: "Работает  %d:%02d:%02d", uptime / 3600, (uptime / 60) % 60, uptime % 60))
        }
        self.label.text = lines.joined(separator: "\n")
        let width: CGFloat = self.expanded ? 190.0 : 120.0
        let height = CGFloat(lines.count) * 14.0 + 16.0
        var frame = window.frame
        frame.size = CGSize(width: width, height: height)
        let bounds = UIScreen.main.bounds
        frame.origin.x = min(frame.origin.x, bounds.width - width)
        frame.origin.y = min(frame.origin.y, bounds.height - height)
        window.frame = frame
        self.label.frame = CGRect(x: 10.0, y: 8.0, width: width - 20.0, height: height - 16.0)
    }
}
