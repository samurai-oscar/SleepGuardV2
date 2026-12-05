import SwiftUI

struct SettingsView: View {
    @ObservedObject var manager: SleepGuardManager
    @Environment(\.dismiss) var dismiss

    @State private var editingSchedule: SleepSchedule?
    @State private var isAddingNewSchedule = false

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("總開關與條件")) {
                    Toggle("啟動背景守護", isOn: $manager.isGuardEnabled)
                    Toggle("僅在充電時啟用", isOn: $manager.onlyWhenCharging)
                }

                Section(header: Text("自訂守護時段（左滑可刪除）")) {
                    ForEach($manager.schedules) { $schedule in
                        HStack {
                            Button(action: {
                                editingSchedule = schedule
                            }) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(schedule.name.isEmpty ? "未命名時段" : schedule.name)
                                        .font(.headline)
                                        .foregroundColor(.primary)
                                    Text(schedule.timeRangeText)
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                }
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Toggle("", isOn: $schedule.isEnabled)
                                .labelsHidden()
                        }
                    }
                    .onDelete(perform: manager.deleteSchedules)

                    Button(action: {
                        isAddingNewSchedule = true
                    }) {
                        Label("新增時段", systemImage: "plus.circle.fill")
                    }
                }

                Section(header: Text("靜止偵測與倒數設定")) {
                    Picker("手機靜止多久觸發", selection: $manager.stillnessLimitSeconds) {
                        Text("5 分鐘（推薦）").tag(300)
                        Text("10 分鐘").tag(600)
                        Text("15 秒（快速測試用）").tag(15)
                    }

                    Picker("晃動偵測靈敏度", selection: $manager.sensitivity) {
                        ForEach(MotionSensitivity.allCases) { level in
                            Text(level.rawValue).tag(level)
                        }
                    }

                    Picker("倒數緩衝時間", selection: $manager.countdownSeconds) {
                        Text("10 秒").tag(10)
                        Text("15 秒").tag(15)
                        Text("30 秒").tag(30)
                    }
                }
            }
            .navigationTitle("守護設定")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(isPresented: $isAddingNewSchedule) {
                ScheduleEditorView(
                    schedule: SleepSchedule(name: "午休 / 自訂時段", startHour: 13, startMinute: 0, endHour: 14, endMinute: 0, isEnabled: true),
                    isNew: true
                ) { newSchedule in
                    manager.addSchedule(newSchedule)
                }
            }
            .sheet(item: $editingSchedule) { schedule in
                ScheduleEditorView(schedule: schedule, isNew: false) { updatedSchedule in
                    manager.updateSchedule(updatedSchedule)
                }
            }
        }
    }
}

struct ScheduleEditorView: View {
    @State var schedule: SleepSchedule
    let isNew: Bool
    let onSave: (SleepSchedule) -> Void
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("時段名稱")) {
                    TextField("例如：夜間睡眠、午休", text: $schedule.name)
                }

                Section(header: Text("時間區間（支援跨日）")) {
                    DatePicker("開始時間", selection: $schedule.startDate, displayedComponents: .hourAndMinute)
                    DatePicker("結束時間", selection: $schedule.endDate, displayedComponents: .hourAndMinute)
                }

                Section {
                    Toggle("啟用此時段", isOn: $schedule.isEnabled)
                }
            }
            .navigationTitle(isNew ? "新增時段" : "編輯時段")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") {
                        onSave(schedule)
                        dismiss()
                    }
                }
            }
        }
    }
}
