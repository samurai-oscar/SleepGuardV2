# SleepGuard v4 (iOS 背景動作偵測＋純畫面靜音提醒版)

- 完全移除震動與音效提醒，改為純畫面顯示（背景時於畫面頂部彈出靜音橫幅，前景時顯示全螢幕倒數遮罩）。
- 支援多時段自訂（跨日）、5 分鐘 / 10 分鐘靜止偵測與自動暫停所有 APP 影音。

## 更新方式
將 `Sources/` 內的 `SleepGuardManager.swift`、`ContentView.swift`、`SettingsView.swift` 上傳覆蓋到你的 GitHub 專案（若還沒上傳過 v3 的 `project.yml`，也請一併覆蓋根目錄的 `project.yml`），等 Actions 跑完下載 `.ipa` 即可。
