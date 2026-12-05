import SwiftUI

struct ContentView: View {
    @StateObject private var manager = SleepGuardManager()
    @State private var showSettings = false

    var body: some View {
        ZStack {
            NavigationView {
                ScrollView {
                    VStack(spacing: 20) {
                        // MARK: - 主狀態卡片
                        VStack(spacing: 14) {
                            ZStack {
                                Circle()
                                    .fill(statusColor.opacity(0.18))
                                    .frame(width: 96, height: 96)
                                Image(systemName: statusIcon)
                                    .font(.system(size: 42))
                                    .foregroundColor(statusColor)
                            }

                            Text(statusTitle)
                                .font(.title2).bold()

                            Text(manager.lastStatusMessage)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)

                            if manager.state == .monitoring {
                                VStack(spacing: 8) {
                                    Text("目前靜止：\(formatSeconds(manager.currentStillSeconds)) / \(formatSeconds(manager.stillnessLimitSeconds))")
                                        .font(.system(.headline, design: .monospaced))
                                        .foregroundColor(.primary)

                                    ProgressView(value: Double(manager.currentStillSeconds), total: Double(max(1, manager.stillnessLimitSeconds)))
                                        .tint(.green)
                                        .padding(.horizontal, 16)
                                }
                                .padding(.top, 6)
                            }

                            if manager.state == .sleeping {
                                Button(action: { manager.resumeAfterSleep() }) {
                                    Text("重新恢復守護")
                                        .font(.headline)
                                        .padding(.horizontal, 24)
                                        .padding(.vertical, 10)
                                        .background(Color.purple)
                                        .foregroundColor(.white)
                                        .cornerRadius(20)
                                }
                                .padding(.top, 4)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(24)
                        .background(Color(.secondarySystemBackground))
                        .cornerRadius(20)

                        // MARK: - 啟動 / 停止大按鈕
                        Button(action: { manager.toggleGuard() }) {
                            HStack {
                                Image(systemName: manager.isGuardEnabled ? "stop.circle.fill" : "play.circle.fill")
                                    .font(.title2)
                                Text(manager.isGuardEnabled ? "關閉背景守護" : "啟動背景守護")
                                    .font(.headline)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(manager.isGuardEnabled ? Color.red.opacity(0.9) : Color.blue)
                            .foregroundColor(.white)
                            .cornerRadius(16)
                        }

                        // MARK: - 動作感測器即時狀態
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("加速度計 ＋ 陀螺儀即時微動", systemImage: "gyroscope")
                                    .font(.subheadline).bold()
                                Spacer()
                                Text(manager.sensitivity.rawValue)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(Color(.tertiarySystemFill))
                                        .frame(height: 12)
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(manager.currentMotionLevel > 0.2 ? Color.blue : Color.green)
                                        .frame(width: max(6, geo.size.width * CGFloat(manager.currentMotionLevel)), height: 12)
                                        .animation(.easeOut(duration: 0.2), value: manager.currentMotionLevel)
                                }
                            }
                            .frame(height: 12)

                            Text("提示：啟動後可直接切回桌面滑 TikTok、YouTube、IG 等任何 APP。手機靜止達設定時間時，會在畫面頂部顯示靜音橫幅（不震動、無音效），輕搖手機即可取消。")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(16)
                        .background(Color(.secondarySystemBackground))
                        .cornerRadius(16)

                        // MARK: - 目前排程摘要與快速測試
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("已啟用的守護時段", systemImage: "clock.fill")
                                    .font(.subheadline).bold()
                                Spacer()
                                Button("編輯時段") { showSettings = true }
                                    .font(.caption).bold()
                            }

                            let enabledSchedules = manager.schedules.filter { $0.isEnabled }
                            if enabledSchedules.isEmpty {
                                Text("尚未啟用任何時段，請點選右上角設定新增。")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            } else {
                                ForEach(enabledSchedules) { item in
                                    HStack {
                                        Text(item.name.isEmpty ? "自訂時段" : item.name)
                                            .font(.subheadline)
                                        Spacer()
                                        Text(item.timeRangeText)
                                            .font(.system(.subheadline, design: .monospaced))
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }

                            Divider()

                            Button(action: { manager.triggerCountdownTestNow() }) {
                                HStack {
                                    Image(systemName: "bolt.fill")
                                    Text("立即模擬靜止（測試靜音畫面提醒）")
                                        .font(.subheadline).bold()
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color(.tertiarySystemFill))
                                .cornerRadius(10)
                            }
                        }
                        .padding(16)
                        .background(Color(.secondarySystemBackground))
                        .cornerRadius(16)
                    }
                    .padding(16)
                }
                .navigationTitle("SleepGuard 背景守護")
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(action: { showSettings = true }) {
                            Image(systemName: "gearshape.fill")
                        }
                    }
                }
                .sheet(isPresented: $showSettings) {
                    SettingsView(manager: manager)
                }
            }

            // MARK: - 前景全螢幕倒數顯示遮罩（純視覺提醒，不震動）
            if case .countingDown(let remaining) = manager.state {
                Color.black.opacity(0.88)
                    .ignoresSafeArea()
                    .onTapGesture { manager.cancelCountdown() }

                VStack(spacing: 22) {
                    Image(systemName: "moon.zzz.fill")
                        .font(.system(size: 60))
                        .foregroundColor(.yellow)

                    Text("偵測到手機已靜止")
                        .font(.title2).bold()
                        .foregroundColor(.white)

                    Text("\(remaining)")
                        .font(.system(size: 80, weight: .bold, design: .rounded))
                        .foregroundColor(.yellow)

                    Text("秒後將自動暫停所有影音播放")
                        .foregroundColor(.white.opacity(0.8))

                    Button(action: { manager.cancelCountdown() }) {
                        Text("我還醒著（點擊或輕搖取消）")
                            .font(.headline)
                            .padding(.horizontal, 28)
                            .padding(.vertical, 14)
                            .background(Color.white)
                            .foregroundColor(.black)
                            .cornerRadius(26)
                    }
                    .padding(.top, 8)
                }
                .padding()
                .transition(.opacity)
            }
        }
    }

    private var statusColor: Color {
        switch manager.state {
        case .idle: return .gray
        case .waitingSchedule: return .blue
        case .monitoring: return .green
        case .countingDown: return .orange
        case .sleeping: return .purple
        }
    }

    private var statusIcon: String {
        switch manager.state {
        case .idle: return "moon.stars"
        case .waitingSchedule: return "clock.badge.checkmark"
        case .monitoring: return "shield.lefthalf.filled.badge.checkmark"
        case .countingDown: return "exclamationmark.triangle.fill"
        case .sleeping: return "zzz"
        }
    }

    private var statusTitle: String {
        switch manager.state {
        case .idle: return "守護已關閉"
        case .waitingSchedule: return "排程待命中"
        case .monitoring: return "背景守護中"
        case .countingDown: return "即將暫停所有影音"
        case .sleeping: return "已執行休眠暫停"
        }
    }

    private func formatSeconds(_ total: Int) -> String {
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}
