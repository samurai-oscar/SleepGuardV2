import SwiftUI
import UIKit
import CoreMotion
import AVFoundation
import UserNotifications
import Combine

struct SleepSchedule: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var startHour: Int
    var startMinute: Int
    var endHour: Int
    var endMinute: Int
    var isEnabled: Bool = true

    var startDate: Date {
        get {
            Calendar.current.date(from: DateComponents(hour: startHour, minute: startMinute)) ?? Date()
        }
        set {
            let comps = Calendar.current.dateComponents([.hour, .minute], from: newValue)
            startHour = comps.hour ?? 23
            startMinute = comps.minute ?? 0
        }
    }

    var endDate: Date {
        get {
            Calendar.current.date(from: DateComponents(hour: endHour, minute: endMinute)) ?? Date()
        }
        set {
            let comps = Calendar.current.dateComponents([.hour, .minute], from: newValue)
            endHour = comps.hour ?? 6
            endMinute = comps.minute ?? 0
        }
    }

    var timeRangeText: String {
        String(format: "%02d:%02d - %02d:%02d", startHour, startMinute, endHour, endMinute)
    }

    func contains(date: Date) -> Bool {
        guard isEnabled else { return false }
        let cal = Calendar.current
        let nowMins = cal.component(.hour, from: date) * 60 + cal.component(.minute, from: date)
        let startMins = startHour * 60 + startMinute
        let endMins = endHour * 60 + endMinute

        if startMins <= endMins {
            return nowMins >= startMins && nowMins <= endMins
        } else {
            return nowMins >= startMins || nowMins <= endMins
        }
    }
}

enum MotionSensitivity: String, CaseIterable, Codable, Identifiable {
    case high = "高（微動即重置）"
    case medium = "中（推薦）"
    case low = "低（需明顯晃動）"

    var id: String { rawValue }

    var accelThreshold: Double {
        switch self {
        case .high: return 0.03
        case .medium: return 0.06
        case .low: return 0.12
        }
    }

    var gyroThreshold: Double {
        switch self {
        case .high: return 0.08
        case .medium: return 0.16
        case .low: return 0.30
        }
    }
}

enum GuardState: Equatable {
    case idle
    case waitingSchedule
    case monitoring
    case countingDown(Int)
    case sleeping
}

class SleepGuardManager: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    private let schedulesKey = "SG_v4_Schedules"
    private let stillLimitKey = "SG_v4_StillLimit"
    private let countdownKey = "SG_v4_Countdown"
    private let enabledKey = "SG_v4_Enabled"
    private let chargingKey = "SG_v4_OnlyCharging"
    private let sensitivityKey = "SG_v4_Sensitivity"

    // MARK: - 使用者設定
    @Published var isGuardEnabled: Bool = false {
        didSet { saveSettings(); evaluateSchedule() }
    }
    @Published var schedules: [SleepSchedule] = [] {
        didSet { saveSettings(); evaluateSchedule() }
    }
    @Published var stillnessLimitSeconds: Int = 300 { // 預設 5 分鐘
        didSet { saveSettings() }
    }
    @Published var countdownSeconds: Int = 15 {
        didSet { saveSettings() }
    }
    @Published var onlyWhenCharging: Bool = false {
        didSet { saveSettings(); evaluateSchedule() }
    }
    @Published var sensitivity: MotionSensitivity = .medium {
        didSet { saveSettings() }
    }

    // MARK: - 即時運行狀態
    @Published var state: GuardState = .idle
    @Published var currentStillSeconds: Int = 0
    @Published var currentMotionLevel: Double = 0.0
    @Published var activeScheduleName: String = ""
    @Published var lastStatusMessage: String = "尚未啟動守護"
    @Published var lastSleepTimeText: String = ""

    private let motionManager = CMMotionManager()
    private var keepAlivePlayer: AVAudioPlayer?
    private var pauseTriggerPlayer: AVAudioPlayer?
    private var tickTimer: Timer?
    private var isLoadingSettings = false
    private var bgTaskId: UIBackgroundTaskIdentifier = .invalid

    override init() {
        super.init()
        UIDevice.current.isBatteryMonitoringEnabled = true
        UNUserNotificationCenter.current().delegate = self
        requestNotificationPermission()
        loadSettings()
        startMainLoop()
    }

    // MARK: - 通知權限（純畫面橫幅，完全無聲不震動）
    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge]) { _, _ in }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }

    private func sendSilentBanner(title: String, body: String, identifier: String = "SleepGuardAlert") {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = nil
        content.interruptionLevel = .active
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    // MARK: - 儲存與讀取
    private func loadSettings() {
        isLoadingSettings = true
        defer { isLoadingSettings = false }

        let d = UserDefaults.standard
        isGuardEnabled = d.bool(forKey: enabledKey)
        onlyWhenCharging = d.bool(forKey: chargingKey)

        let savedStill = d.integer(forKey: stillLimitKey)
        if savedStill > 0 { stillnessLimitSeconds = savedStill }

        let savedCountdown = d.integer(forKey: countdownKey)
        if savedCountdown > 0 { countdownSeconds = savedCountdown }

        if let rawSens = d.string(forKey: sensitivityKey),
           let sens = MotionSensitivity(rawValue: rawSens) {
            sensitivity = sens
        }

        if let data = d.data(forKey: schedulesKey),
           let decoded = try? JSONDecoder().decode([SleepSchedule].self, from: data),
           !decoded.isEmpty {
            schedules = decoded
        } else {
            schedules = [
                SleepSchedule(name: "夜間睡眠", startHour: 23, startMinute: 0, endHour: 6, endMinute: 0, isEnabled: true)
            ]
        }
    }

    private func saveSettings() {
        guard !isLoadingSettings else { return }
        let d = UserDefaults.standard
        d.set(isGuardEnabled, forKey: enabledKey)
        d.set(stillnessLimitSeconds, forKey: stillLimitKey)
        d.set(countdownSeconds, forKey: countdownKey)
        d.set(onlyWhenCharging, forKey: chargingKey)
        d.set(sensitivity.rawValue, forKey: sensitivityKey)
        if let encoded = try? JSONEncoder().encode(schedules) {
            d.set(encoded, forKey: schedulesKey)
        }
    }

    // MARK: - 時段編輯
    func addSchedule(_ schedule: SleepSchedule) {
        schedules.append(schedule)
    }

    func updateSchedule(_ schedule: SleepSchedule) {
        if let idx = schedules.firstIndex(where: { $0.id == schedule.id }) {
            schedules[idx] = schedule
        }
    }

    func deleteSchedules(at offsets: IndexSet) {
        schedules.remove(atOffsets: offsets)
    }

    // MARK: - 主迴圈（每秒更新）
    private func startMainLoop() {
        tickTimer?.invalidate()
        evaluateSchedule()
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.onOneSecondTick()
        }
        if let timer = tickTimer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    func toggleGuard() {
        isGuardEnabled.toggle()
    }

    func evaluateSchedule() {
        guard !isLoadingSettings else { return }

        guard isGuardEnabled else {
            stopAllMonitoring(newState: .idle, message: "尚未啟動守護")
            return
        }

        if onlyWhenCharging {
            let bState = UIDevice.current.batteryState
            if bState != .charging && bState != .full {
                stopAllMonitoring(newState: .waitingSchedule, message: "等待充電中（已設定僅充電時啟用）")
                return
            }
        }

        if let active = schedules.first(where: { $0.contains(date: Date()) }) {
            activeScheduleName = active.name.isEmpty ? active.timeRangeText : active.name
            if state == .idle || state == .waitingSchedule {
                startBackgroundMonitoring()
            }
        } else {
            activeScheduleName = ""
            if state != .waitingSchedule && state != .sleeping {
                stopAllMonitoring(newState: .waitingSchedule, message: "等待進入排程時段")
            }
        }
    }

    private func onOneSecondTick() {
        guard isGuardEnabled else { return }

        switch state {
        case .idle, .waitingSchedule:
            evaluateSchedule()

        case .monitoring:
            if onlyWhenCharging {
                let bState = UIDevice.current.batteryState
                if bState != .charging && bState != .full {
                    stopAllMonitoring(newState: .waitingSchedule, message: "已拔除充電，暫停守護")
                    return
                }
            }
            if schedules.first(where: { $0.contains(date: Date()) }) == nil {
                stopAllMonitoring(newState: .waitingSchedule, message: "已離開排程時段")
                return
            }

            currentStillSeconds += 1
            if currentStillSeconds >= stillnessLimitSeconds {
                startCountdown()
            }

        case .countingDown(let remaining):
            let next = remaining - 1
            if next <= 0 {
                triggerSleepAndPauseAllMedia()
            } else {
                state = .countingDown(next)
            }

        case .sleeping:
            break
        }
    }

    // MARK: - 啟動背景動作感測 + 靜音保活
    private func startBackgroundMonitoring() {
        state = .monitoring
        currentStillSeconds = 0
        lastStatusMessage = "背景守護中（可切至任何 APP）"

        startKeepAliveAudio()
        startMotionSensors()
    }

    private func stopAllMonitoring(newState: GuardState, message: String) {
        state = newState
        currentStillSeconds = 0
        currentMotionLevel = 0.0
        lastStatusMessage = message
        motionManager.stopDeviceMotionUpdates()
        keepAlivePlayer?.stop()
    }

    private func startMotionSensors() {
        guard motionManager.isDeviceMotionAvailable else {
            lastStatusMessage = "此裝置不支援動作感測器"
            return
        }
        motionManager.deviceMotionUpdateInterval = 0.5
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self = self, let m = motion else { return }

            let acc = m.userAcceleration
            let rot = m.rotationRate

            let accMag = sqrt(acc.x * acc.x + acc.y * acc.y + acc.z * acc.z)
            let rotMag = sqrt(rot.x * rot.x + rot.y * rot.y + rot.z * rot.z)

            let normalized = min(1.0, max(accMag / 0.25, rotMag / 0.8))
            self.currentMotionLevel = normalized

            if accMag > self.sensitivity.accelThreshold || rotMag > self.sensitivity.gyroThreshold {
                if case .countingDown = self.state {
                    self.cancelCountdown(reason: "偵測到晃動，已取消休眠")
                } else if self.state == .monitoring {
                    self.currentStillSeconds = 0
                }
            }
        }
    }

    // MARK: - 倒數提醒與強制暫停所有 APP 影音（純畫面提示，不震動）
    func triggerCountdownTestNow() {
        if !isGuardEnabled { isGuardEnabled = true }
        startKeepAliveAudio()
        startMotionSensors()
        startCountdown()
    }

    private func startCountdown() {
        state = .countingDown(countdownSeconds)
        lastStatusMessage = "即將暫停所有影音，輕搖手機取消"
        sendSilentBanner(
            title: "SleepGuard：即將自動暫停影音",
            body: "\(countdownSeconds) 秒後將暫停所有播放。若您還醒著，請輕搖一下手機取消！"
        )
    }

    func cancelCountdown(reason: String = "已手動取消，繼續守護") {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["SleepGuardAlert"])
        currentStillSeconds = 0
        state = .monitoring
        lastStatusMessage = reason
    }

    private func triggerSleepAndPauseAllMedia() {
        state = .sleeping
        motionManager.stopDeviceMotionUpdates()
        keepAlivePlayer?.stop()

        // 申請短暫背景執行保護，防止切換音訊模式瞬間被 iOS 凍結
        bgTaskId = UIApplication.shared.beginBackgroundTask(withName: "PauseAllMedia") { [weak self] in
            if let id = self?.bgTaskId, id != .invalid {
                UIApplication.shared.endBackgroundTask(id)
                self?.bgTaskId = .invalid
            }
        }

        let session = AVAudioSession.sharedInstance()
        // 1. 先關閉原本的混音 Session，強制系統重置音訊狀態
        try? session.setActive(false)

        // 2. 延遲 0.15 秒後，改用獨佔模式重新搶奪音訊焦點，強制中斷 YouTube / TikTok
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self = self else { return }
            do {
                try session.setCategory(.playback, mode: .spokenAudio, options: [])
                try session.setActive(true)

                let wavData = self.makeSilentWavData(durationSeconds: 2.0)
                self.pauseTriggerPlayer = try AVAudioPlayer(data: wavData)
                self.pauseTriggerPlayer?.volume = 0.5
                self.pauseTriggerPlayer?.play()

                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                    self?.pauseTriggerPlayer?.stop()
                    try? AVAudioSession.sharedInstance().setActive(false)
                    if let id = self?.bgTaskId, id != .invalid {
                        UIApplication.shared.endBackgroundTask(id)
                        self?.bgTaskId = .invalid
                    }
                }
            } catch {
                print("Audio interrupt error:", error)
                if self.bgTaskId != .invalid {
                    UIApplication.shared.endBackgroundTask(self.bgTaskId)
                    self.bgTaskId = .invalid
                }
            }
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        let timeStr = formatter.string(from: Date())
        lastSleepTimeText = timeStr
        lastStatusMessage = "已於 \(timeStr) 自動暫停所有影音"

        sendSilentBanner(
            title: "SleepGuard 已協助進入休眠",
            body: "已於 \(timeStr) 自動暫停影音播放，螢幕將依系統設定自動鎖定省電。",
            identifier: "SleepGuardDone"
        )
    }

    func resumeAfterSleep() {
        currentStillSeconds = 0
        if isGuardEnabled {
            startBackgroundMonitoring()
        } else {
            state = .idle
        }
    }

    // MARK: - 背景靜音保活
    private func startKeepAliveAudio() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            if keepAlivePlayer == nil {
                let wavData = makeSilentWavData(durationSeconds: 2.0)
                keepAlivePlayer = try AVAudioPlayer(data: wavData)
                keepAlivePlayer?.numberOfLoops = -1
                keepAlivePlayer?.volume = 0.001
            }
            if keepAlivePlayer?.isPlaying == false {
                keepAlivePlayer?.play()
            }
        } catch {
            print("KeepAlive audio error:", error)
        }
    }

    private func makeSilentWavData(durationSeconds: Double) -> Data {
        let sampleRate: UInt32 = 8000
        let numChannels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let numSamples = UInt32(Double(sampleRate) * durationSeconds)
        let dataSize = numSamples * UInt32(numChannels) * UInt32(bitsPerSample / 8)
        let chunkSize = 36 + dataSize

        var data = Data()
        data.append("RIFF".data(using: .ascii)!)
        data.append(withUnsafeBytes(of: chunkSize.littleEndian) { Data($0) })
        data.append("WAVE".data(using: .ascii)!)
        data.append("fmt ".data(using: .ascii)!)
        data.append(withUnsafeBytes(of: UInt32(16).littleEndian) { Data($0) })
        data.append(withUnsafeBytes(of: UInt16(1).littleEndian) { Data($0) })
        data.append(withUnsafeBytes(of: numChannels.littleEndian) { Data($0) })
        data.append(withUnsafeBytes(of: sampleRate.littleEndian) { Data($0) })
        let byteRate = sampleRate * UInt32(numChannels) * UInt32(bitsPerSample / 8)
        data.append(withUnsafeBytes(of: byteRate.littleEndian) { Data($0) })
        let blockAlign = numChannels * (bitsPerSample / 8)
        data.append(withUnsafeBytes(of: blockAlign.littleEndian) { Data($0) })
        data.append(withUnsafeBytes(of: bitsPerSample.littleEndian) { Data($0) })
        data.append("data".data(using: .ascii)!)
        data.append(withUnsafeBytes(of: dataSize.littleEndian) { Data($0) })
        data.append(Data(count: Int(dataSize)))
        return data
    }
}
