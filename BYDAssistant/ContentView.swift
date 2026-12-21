import SwiftUI

final class VM: ObservableObject {
    @Published var s: [String: Any] = [:]
    @Published var message: String = ""
    @Published var showResult = false
    @Published var confirmAction: String?

    private var demo: Bool { Core.shared.loadConfig()["demo_mode"] as? Bool ?? true }

    func refresh() { s = Core.shared.state() }

    func checkin() {
        let r = Core.shared.checkin(trigger: "手動點擊")
        message = "\(r["status"] as? String ?? "")\n\(r["message"] as? String ?? "")"
        showResult = true; refresh()
    }
    func snapshot() {
        _ = Core.shared.snapshot()
        message = demo ? "已刷新（演示資料）" : "已刷新，請看原始回應摘要"
        showResult = true; refresh()
    }
    func pushTest() {
        let r = Core.shared.push("比亞迪簽到測試通知", "這是從 iOS 控制台發出的測試訊息", force: true)
        message = r["message"] as? String ?? ""
        showResult = true; refresh()
    }
    func resetToday() { _ = Core.shared.resetToday(); message = "已重置今日狀態"; showResult = true; refresh() }

    func saveMain(demo: Bool, schedule: Bool, time: Date) {
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        Core.shared.saveConfig(["demo_mode": demo, "schedule": ["enabled": schedule, "time": f.string(from: time)]])
        message = "模式與排程已儲存"; showResult = true; refresh()
    }
    func saveWS(_ dict: [String: String]) {
        var p: [String: Any] = [:]
        for (k, v) in dict where !v.isEmpty { p[k] = v }
        if !p.isEmpty { Core.shared.saveConfig(["watch_session": p]); message = "手錶會話憑證已存本機"; showResult = true; refresh() }
    }
    func importCurl(_ key: String, _ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        do {
            let sum = try Core.shared.curlSummary(text)
            var t = Core.shared.loadConfig()["curl_templates"] as? [String: Any] ?? [:]
            t[key] = text
            Core.shared.saveConfig(["curl_templates": t])
            message = "已匯入 \(key)：\(sum["method"] as? String ?? "") \(sum["host"] as? String ?? "") · \(sum["body_len"] as? Int ?? 0) chars"
        } catch { message = "匯入失敗：\(error.localizedDescription)" }
        showResult = true; refresh()
    }
    func clearCurl(_ key: String) {
        var t = Core.shared.loadConfig()["curl_templates"] as? [String: Any] ?? [:]
        t[key] = ""
        Core.shared.saveConfig(["curl_templates": t]); message = "\(key) 模板已清除"; showResult = true; refresh()
    }
    func savePush(_ p: [String: Any]) {
        Core.shared.saveConfig(["push": p]); message = "推送設定已儲存"; showResult = true; refresh()
    }
    func saveControl(_ pin: String, _ ack: Bool) {
        var c: [String: Any] = ["acknowledged": ack]
        if !pin.isEmpty { c["pin"] = pin }
        Core.shared.saveConfig(["control": c]); message = "控車設定已儲存"; showResult = true; refresh()
    }
    func control(_ action: String, params: [String: Any]) {
        let r = Core.shared.remoteControl(action, params: params, confirm: true)
        message = r["message"] as? String ?? ""
        showResult = true; refresh()
    }
    func clearAll() {
        _ = Core.shared.clearCredentials(); message = "已清除全部憑證並切回演示模式"; showResult = true; refresh()
    }
}

struct ContentView: View {
    @StateObject private var vm = VM()
    var body: some View {
        TabView {
            Overview().environmentObject(vm).tabItem { Label("總覽", systemImage: "house.fill") }
            VehicleView().environmentObject(vm).tabItem { Label("車況", systemImage: "car.fill") }
            ControlView().environmentObject(vm).tabItem { Label("控車", systemImage: "power") }
            SettingsView().environmentObject(vm).tabItem { Label("設定", systemImage: "gearshape.fill") }
            LogsView().environmentObject(vm).tabItem { Label("日誌", systemImage: "doc.text.fill") }
            HelpView().environmentObject(vm).tabItem { Label("說明", systemImage: "questionmark.circle.fill") }
        }
        .preferredColorScheme(.dark)
        .onAppear { vm.refresh() }
        .alert("操作結果", isPresented: $vm.showResult) {
            Button("確定", role: .cancel) { }
        } message: {
            Text(vm.message)
        }
    }
}

// ---------------------------------------------------------------- 總覽
struct Overview: View {
    @EnvironmentObject var vm: VM
    private var s: [String: Any] { vm.s }
    private var demo: Bool { s["demo_mode"] as? Bool ?? true }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    HStack {
                        Label(demo ? "演示模式 · 不發真實請求" : "真實模式 · 僅回報 HTTP 狀態",
                              systemImage: demo ? "circle.dashed" : "bolt.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(demo ? .yellow : .red)
                        Spacer()
                    }
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        Card(title: "今日簽到", value: todayText, hint: todayHint)
                        Card(title: "可用積分", value: pointsText, hint: demo ? "演示數值" : "請至官方 App 確認")
                        Card(title: "每日排程", value: scheduleText, hint: demo ? "演示模式下不觸發" : "當天已送出會跳過")
                        Card(title: "模板就緒", value: templateText, hint: "共 6 類")
                    }
                    HStack(spacing: 10) {
                        Button("立即簽到") { vm.checkin() }.buttonStyle(.borderedProminent).tint(.yellow)
                        Button("刷新車況") { vm.snapshot() }.buttonStyle(.bordered)
                        Button("測試推送") { vm.pushTest() }.buttonStyle(.bordered)
                    }
                    Button("重置今日狀態") { vm.resetToday() }.font(.caption).foregroundColor(.secondary)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("最近簽到紀錄").font(.headline)
                        let rows = (s["history"] as? [[String: Any]] ?? []).filter { ($0["type"] as? String) != "reset" }.prefix(12)
                        if rows.isEmpty { Text("暫無紀錄").font(.caption).foregroundColor(.secondary) }
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                            HStack {
                                Text((r["demo"] as? Bool ?? false) ? "演示" : ((r["sent"] as? Bool ?? false) ? "已送出" : "失敗"))
                                    .font(.caption2).padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.secondary.opacity(0.2)).cornerRadius(8)
                                Text(r["status"] as? String ?? "").font(.caption)
                                Spacer()
                                Text(r["ts"] as? String ?? "").font(.caption2).foregroundColor(.secondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding()
                    .background(Color(.secondarySystemBackground)).cornerRadius(12)
                }
                .padding()
            }
            .navigationTitle("比亞迪簽到助手")
        }
    }
    private var todayText: String {
        let t = (s["today"] as? [String: Any])?["record"] as? [String: Any]
        if t == nil { return "尚未送出" }
        return (t?["demo"] as? Bool ?? false) ? "演示（未發送）" : "已送出（未驗證）"
    }
    private var todayHint: String {
        let t = (s["today"] as? [String: Any])?["record"] as? [String: Any]
        return t?["status"] as? String ?? "今日尚無紀錄"
    }
    private var pointsText: String {
        guard let v = (s["snapshot"] as? [String: Any])?["points"] else { return "—" }
        return (v as? Int).map(String.init) ?? "—"
    }
    private var scheduleText: String {
        let sc = s["schedule"] as? [String: Any] ?? [:]
        return (sc["enabled"] as? Bool ?? false) ? (sc["time"] as? String ?? "—") : "未啟用"
    }
    private var templateText: String {
        let t = s["templates"] as? [String: Bool] ?? [:]
        return "\(t.values.filter { $0 }.count) / 6"
    }
}

struct Card: View {
    let title: String; let value: String; let hint: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundColor(.secondary)
            Text(value).font(.title3.weight(.semibold)).minimumScaleFactor(0.7)
            Text(hint).font(.caption2).foregroundColor(.secondary).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding()
        .background(Color(.secondarySystemBackground)).cornerRadius(12)
    }
}

// ---------------------------------------------------------------- 車況
struct VehicleView: View {
    @EnvironmentObject var vm: VM
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    let snap = vm.s["snapshot"] as? [String: Any] ?? [:]
                    let st = snap["status"] as? [String: Any] ?? [:]
                    Label((snap["demo"] as? Bool ?? false) ? "以下全部是演示資料，未讀取你的車輛" : "真實模式：僅顯示原始回應摘要",
                          systemImage: "info.circle").font(.caption).foregroundColor(.secondary)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        Card(title: "車門 / 胎壓", value: st["doors"] as? String ?? "—", hint: "")
                        Card(title: "充電狀態", value: st["charge"] as? String ?? "—", hint: "")
                        Card(title: "電量 SOC", value: "\(st["soc"] as? Int ?? 0) %", hint: "")
                        Card(title: "定位", value: st["gps"] as? String ?? "—", hint: "")
                    }
                    VStack(alignment: .leading) {
                        Text("最近 7 天能耗").font(.headline)
                        let vals = snap["energy"] as? [Int] ?? []
                        if vals.isEmpty { Text("尚無能耗資料").font(.caption).foregroundColor(.secondary) }
                        else {
                            HStack(alignment: .bottom, spacing: 6) {
                                ForEach(Array(vals.enumerated()), id: \.offset) { _, v in
                                    VStack {
                                        Rectangle().fill(Color.blue.opacity(0.75))
                                            .frame(width: 22, height: CGFloat(max(6, v * 5)))
                                        Text("\(v)").font(.caption2)
                                    }
                                }
                            }.frame(height: 130)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding()
                    .background(Color(.secondarySystemBackground)).cornerRadius(12)
                    VStack(alignment: .leading) {
                        Text("行動足跡").font(.headline)
                        ForEach(Array((snap["footprints"] as? [[String: Any]] ?? []).enumerated()), id: \.offset) { _, f in
                            HStack {
                                Text(f["label"] as? String ?? "").font(.caption)
                                Spacer()
                                Text("\(f["km"] as? Double ?? 0) km · SOC \(f["soc"] as? Int ?? 0)%").font(.caption2).foregroundColor(.secondary)
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding()
                    .background(Color(.secondarySystemBackground)).cornerRadius(12)
                    Button("刷新車況") { vm.snapshot() }.buttonStyle(.bordered)
                }.padding()
            }.navigationTitle("車況")
        }
    }
}

// ---------------------------------------------------------------- 遠端控車
struct ControlView: View {
    @EnvironmentObject var vm: VM
    @State private var temp = "24"
    @State private var minutes = "15"
    @State private var pin = ""
    @State private var ack = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Text("遠端控車會真的動到你的車。演示模式只會模擬；真實模式需匯入 remote cURL 模板並勾選風險確認。")
                        .font(.caption).foregroundColor(.red).padding()
                        .background(Color.red.opacity(0.08)).cornerRadius(10)
                    GroupBox("空調") {
                        HStack {
                            TextField("溫度 °C", text: $temp).textFieldStyle(.roundedBorder).keyboardType(.numberPad)
                            TextField("時長 分", text: $minutes).textFieldStyle(.roundedBorder).keyboardType(.numberPad)
                        }
                        HStack {
                            Button("開啟空調") { vm.control("ac_on", params: ["temp": temp, "minutes": minutes]) }.buttonStyle(.borderedProminent).tint(.yellow)
                            Button("關閉空調") { vm.control("ac_off", params: [:]) }.buttonStyle(.bordered)
                        }
                    }
                    GroupBox("座椅 / 車窗") {
                        HStack(spacing: 8) {
                            Button("座椅通風") { vm.control("seat_vent", params: [:]) }.buttonStyle(.bordered)
                            Button("座椅加熱") { vm.control("seat_heat", params: [:]) }.buttonStyle(.bordered)
                            Button("車窗透氣") { vm.control("window_vent", params: [:]) }.buttonStyle(.bordered)
                        }
                    }
                    GroupBox("6 位控車 PIN") {
                        SecureField("PIN（選填）", text: $pin).textFieldStyle(.roundedBorder)
                        Toggle("我了解遠端控車風險", isOn: $ack)
                        Button("儲存控車設定") { vm.saveControl(pin, ack) }.buttonStyle(.bordered)
                    }
                }.padding()
            }.navigationTitle("遠端控車")
        }
    }
}

// ---------------------------------------------------------------- 設定
struct SettingsView: View {
    @EnvironmentObject var vm: VM
    @State private var demo = true
    @State private var sched = false
    @State private var time = Date()
    @State private var ws: [String: String] = ["encryToken": "", "signToken": "", "identifier": "", "vin": ""]
    @State private var provider = "serverchan"
    @State private var pushEnabled = false
    @State private var pushFields: [String: String] = ["serverchan_key": "", "bark_url": "", "wechat_webhook": "", "pushplus_token": "", "custom_url": ""]
    @State private var curlText: [String: String] = ["checkin": "", "points": "", "status": "", "energy": "", "gps": "", "remote": ""]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    GroupBox("模式與排程") {
                        Toggle("演示模式（不發任何真實請求）", isOn: $demo)
                        Toggle("啟用每日定時簽到", isOn: $sched)
                        DatePicker("時間", selection: $time, displayedComponents: .hourAndMinute)
                        Button("儲存模式與排程") { vm.saveMain(demo: demo, schedule: sched, time: time) }.buttonStyle(.borderedProminent).tint(.yellow)
                    }
                    GroupBox("手錶會話憑證（推薦 · 不頂號官方 App）") {
                        SecureField("encryToken", text: binding("encryToken")).textFieldStyle(.roundedBorder)
                        SecureField("signToken", text: binding("signToken")).textFieldStyle(.roundedBorder)
                        SecureField("identifier / watch_imei", text: binding("identifier")).textFieldStyle(.roundedBorder)
                        SecureField("車輛 VIN（17 位）", text: binding("vin")).textFieldStyle(.roundedBorder)
                        Button("儲存憑證") { vm.saveWS(ws) }.buttonStyle(.bordered)
                    }
                    GroupBox("cURL 模板匯入（真實請求唯一入口）") {
                        ForEach(["checkin", "points", "status", "energy", "gps", "remote"], id: \.self) { k in
                            VStack(alignment: .leading) {
                                HStack {
                                    Text(k).font(.caption.weight(.semibold))
                                    Spacer()
                                    Button("清除") { vm.clearCurl(k) }.font(.caption)
                                }
                                Text((vm.s["api_paths"] as? [String: String])?[k] ?? "")
                                    .font(.caption2).foregroundColor(.secondary)
                                TextEditor(text: curlBinding(k)).frame(height: 60)
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
                                Button("匯入 \(k)") { vm.importCurl(k, curlText[k] ?? "") }.font(.caption).buttonStyle(.bordered)
                            }
                        }
                    }
                    GroupBox("微信推送通知") {
                        Toggle("啟用推送", isOn: $pushEnabled)
                        Picker("服務", selection: $provider) {
                            Text("Server醬").tag("serverchan"); Text("Bark").tag("bark")
                            Text("企業微信").tag("wechat"); Text("PushPlus").tag("pushplus"); Text("自訂 URL").tag("custom")
                        }
                        SecureField("Server醬 SendKey", text: pb("serverchan_key")).textFieldStyle(.roundedBorder)
                        SecureField("Bark 網址", text: pb("bark_url")).textFieldStyle(.roundedBorder)
                        SecureField("企業微信 Webhook", text: pb("wechat_webhook")).textFieldStyle(.roundedBorder)
                        SecureField("PushPlus Token", text: pb("pushplus_token")).textFieldStyle(.roundedBorder)
                        SecureField("自訂 URL", text: pb("custom_url")).textFieldStyle(.roundedBorder)
                        HStack {
                            Button("儲存推送設定") {
                                var p: [String: Any] = ["enabled": pushEnabled, "provider": provider]
                                for (k, v) in pushFields where !v.isEmpty { p[k] = v }
                                vm.savePush(p)
                            }.buttonStyle(.bordered)
                            Button("發一則測試") { vm.pushTest() }.buttonStyle(.bordered)
                        }
                    }
                    GroupBox("危險區") {
                        Button("清除全部憑證") { vm.clearAll() }.buttonStyle(.borderedProminent).tint(.red)
                    }
                }.padding()
            }.navigationTitle("設定")
            .onAppear {
                let c = Core.shared.loadConfig()
                demo = c["demo_mode"] as? Bool ?? true
                let sc = c["schedule"] as? [String: Any] ?? [:]
                sched = sc["enabled"] as? Bool ?? false
                let f = DateFormatter(); f.dateFormat = "HH:mm"
                time = f.date(from: sc["time"] as? String ?? "08:30") ?? Date()
            }
        }
    }
    func binding(_ k: String) -> Binding<String> {
        Binding(get: { ws[k] ?? "" }, set: { ws[k] = $0 })
    }
    func pb(_ k: String) -> Binding<String> {
        Binding(get: { pushFields[k] ?? "" }, set: { pushFields[k] = $0 })
    }
    func curlBinding(_ k: String) -> Binding<String> {
        Binding(get: { curlText[k] ?? "" }, set: { curlText[k] = $0 })
    }
}

// ---------------------------------------------------------------- 日誌
struct LogsView: View {
    @EnvironmentObject var vm: VM
    var body: some View {
        NavigationStack {
            List {
                ForEach(Array((vm.s["logs"] as? [[String: Any]] ?? []).enumerated()), id: \.offset) { _, r in
                    VStack(alignment: .leading) {
                        HStack {
                            Text(r["level"] as? String ?? "").font(.caption2).foregroundColor(.secondary)
                            Text(r["kind"] as? String ?? "").font(.caption2).foregroundColor(.secondary)
                            Spacer()
                            Text(r["ts"] as? String ?? "").font(.caption2).foregroundColor(.secondary)
                        }
                        Text(r["message"] as? String ?? "").font(.caption)
                    }
                }
            }.navigationTitle("日誌")
        }
    }
}

// ---------------------------------------------------------------- 說明
struct HelpView: View {
    @EnvironmentObject var vm: VM
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    GroupBox("做得到 / 做不到") {
                        Text("做得到：本機 UI、演示模式、cURL 解析與重放、每日排程、冪等去重、四種微信推送、請求與簽到日誌、車控二次確認。")
                        Text("做不到：不重刻 WBSK 白盒 AES 信封、不解密比亞迪回應、不判定積分是否真的入帳、不代你取得或保管任何憑證。")
                        Text("誠實原則：HTTP 2xx 只標「已送出（未驗證）」，絕不顯示「簽到成功 +1」。")
                    }
                    GroupBox("操作流程") {
                        Text("1. 預設演示模式，先按各按鈕測試介面，此時一個真實請求都不會發。\n2. 設定 → cURL 模板匯入，貼 checkin 的抓包 cURL，核對 Host。\n3. 設定 → 取消演示模式、啟用每日定時、選時間。\n4. 設定 → 微信推送，填 Key 並按測試。\n5. 回總覽按立即簽到，到日誌看 HTTP 狀態，再開官方 App 確認積分。")
                    }
                    GroupBox("已驗證的外部端點") {
                        let eps = vm.s["verified_endpoints"] as? [String: String] ?? [:]
                        ForEach(eps.keys.sorted(), id: \.self) { k in
                            Text("\(k): \(eps[k] ?? "")").font(.caption2)
                        }
                    }
                    GroupBox("風險提醒") {
                        Text("這是呼叫比亞迪私有 API 的第三方工具，帳號風控／條款風險無法排除。密碼模式會與官方 App 單端互踢，優先用手錶會話。設定存於本機 UserDefaults，別同步到雲端。")
                    }
                }.padding()
            }.navigationTitle("說明")
        }
    }
}
