import Foundation

/// iOS 版核心：由 Android Core.kt 移植，無第三方依賴。
/// 誠實原則不變：演示模式零真實請求；HTTP 2xx 只代表「已送出（未驗證）」；不解密回應信封。
final class Core {
    static let shared = Core()

    let baseURL = "https://dilinksuperappserver-cn.byd.auto"
    let verifiedEndpoints: [String: String] = [
        "base": "https://dilinksuperappserver-cn.byd.auto",
        "serverchan": "https://sctapi.ftqq.com/",
        "bark": "https://api.day.app/",
        "wechat": "https://qyapi.weixin.qq.com/cgi-bin/webhook/send",
        "pushplus": "https://www.pushplus.plus/send"
    ]
    let apiPaths: [String: String] = [
        "checkin": "/club/sea/commonUc/activity/sign/signIn",
        "points": "/club/sea/cRights/integral/user/user",
        "status": "/control/rc/getStatusNow",
        "energy": "/vehicleInfo/vehicle/getEnergyConsumption",
        "gps": "/vehicleInfo/gps/locationRequestService",
        "remote": "/control/rc/remoteControl",
        "login": "/app/auth/login",
        "vehicles": "/app/auth/getAllListByUserId",
        "realtime": "/vehicleInfo/vehicle/vehicleRealTimeRequest",
        "pin": "/vehicle/vehicleswitch/verifyControlPassword"
    ]
    let templateKeys = ["checkin", "points", "status", "energy", "gps", "remote"]
    private let secretPaths: [(String, String)] = [
        ("account", "password"), ("account", "phone"), ("control", "pin"),
        ("watch_session", "encryToken"), ("watch_session", "signToken"),
        ("watch_session", "identifier"), ("watch_session", "vin"),
        ("push", "serverchan_key"), ("push", "bark_url"),
        ("push", "wechat_webhook"), ("push", "pushplus_token"), ("push", "custom_url")
    ]

    private let defaults = UserDefaults.standard
    private let cfgKey = "byd_assistant_config"
    private let historyKey = "byd_assistant_history"
    private let logsKey = "byd_assistant_logs"
    private var cfgCache: [String: Any]?
    private var snapshotCache: [String: Any]?

    private init() {}

    // ------------------------------------------------------------ 設定
    private func defaultConfig() -> [String: Any] {
        var templates: [String: Any] = [:]
        templateKeys.forEach { templates[$0] = "" }
        return [
            "demo_mode": true,
            "base_url": baseURL,
            "note": "iOS 本機控制台 · 憑證只存這台手機",
            "watch_session": ["encryToken": "", "signToken": "", "identifier": "", "vin": "", "vehicle_brand": "", "identifier_type": "watch_imei"],
            "account": ["phone": "", "password": "", "enabled": false],
            "curl_templates": templates,
            "push": ["enabled": false, "provider": "serverchan", "serverchan_key": "", "bark_url": "", "wechat_webhook": "", "pushplus_token": "", "custom_url": "", "notify_on_success": true, "notify_on_failure": true],
            "schedule": ["enabled": false, "time": "08:30", "retry_hours": 1],
            "control": ["pin": "", "acknowledged": false]
        ]
    }

    func loadConfig() -> [String: Any] {
        if let c = cfgCache { return c }
        var cfg = defaultConfig()
        if let data = defaults.data(forKey: cfgKey),
           let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            merge(base: &cfg, patch: saved)
        }
        cfgCache = cfg
        return cfg
    }

    private func merge(base: inout [String: Any], patch: [String: Any]) {
        for (k, v) in patch {
            if let pv = v as? [String: Any], var bv = base[k] as? [String: Any] {
                merge(base: &bv, patch: pv)
                base[k] = bv
            } else {
                base[k] = v
            }
        }
    }

    @discardableResult
    func saveConfig(_ patch: [String: Any]) -> [String: Any] {
        var cfg = loadConfig()
        merge(base: &cfg, patch: patch)
        cfgCache = cfg
        if let data = try? JSONSerialization.data(withJSONObject: cfg) {
            defaults.set(data, forKey: cfgKey)
        }
        log("system", "info", "設定已儲存（本機 UserDefaults）")
        return publicConfig()
    }

    func publicConfig() -> [String: Any] {
        var c = loadConfig()
        for (section, key) in secretPaths {
            guard var sec = c[section] as? [String: Any] else { continue }
            let v = sec[key] as? String ?? ""
            sec["has_" + key] = !v.isEmpty
            if !v.isEmpty {
                sec[key] = v.count > 8 ? String(v.prefix(4)) + "••••" + String(v.suffix(2)) : "••••"
            }
            c[section] = sec
        }
        if var t = c["curl_templates"] as? [String: Any] {
            for k in templateKeys {
                let has = !(t[k] as? String ?? "").isEmpty
                t["has_" + k] = has
                if has { t[k] = "•••• 已匯入 cURL 模板 ••••" }
            }
            c["curl_templates"] = t
        }
        return c
    }

    func secret(_ section: String, _ key: String) -> String {
        (loadConfig()[section] as? [String: Any])?[key] as? String ?? ""
    }

    func template(_ key: String) -> String {
        (loadConfig()["curl_templates"] as? [String: Any])?[key] as? String ?? ""
    }

    // ------------------------------------------------------------ 時間 / 儲存
    private func now() -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f.string(from: Date())
    }
    private func today() -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
    private func readArray(_ key: String) -> [[String: Any]] {
        guard let data = defaults.data(forKey: key),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr
    }
    private func appendArray(_ key: String, _ obj: [String: Any], max: Int) {
        var arr = readArray(key)
        arr.append(obj)
        if arr.count > max { arr = Array(arr.suffix(max)) }
        if let data = try? JSONSerialization.data(withJSONObject: arr) { defaults.set(data, forKey: key) }
    }
    func log(_ kind: String, _ level: String = "info", _ message: String = "", _ extra: [String: Any] = [:]) {
        var r: [String: Any] = ["ts": now(), "kind": kind, "level": level, "message": message]
        for (k, v) in extra { r[k] = v }
        appendArray(logsKey, r, max: 400)
    }
    private func addHistory(_ rec: [String: Any]) {
        var r = rec
        r["ts"] = now()
        if r["date"] == nil { r["date"] = today() }
        appendArray(historyKey, r, max: 200)
    }
    func todayRecord() -> [String: Any]? {
        for r in readArray(historyKey).reversed() {
            if r["date"] as? String != today() { continue }
            if r["type"] as? String == "reset" { return nil }
            if r["type"] as? String == "checkin" { return r }
        }
        return nil
    }

    // ------------------------------------------------------------ cURL 解析
    private func shellSplit(_ s: String) -> [String] {
        var out: [String] = []
        var cur = ""
        var quote: Character? = nil
        var escape = false
        for ch in s {
            if escape { cur.append(ch); escape = false; continue }
            if ch == "\\" && quote != "'" { escape = true; continue }
            if let q = quote {
                if ch == q { quote = nil } else { cur.append(ch) }
                continue
            }
            if ch == "'" || ch == "\"" { quote = ch; continue }
            if ch.isWhitespace {
                if !cur.isEmpty { out.append(cur); cur = "" }
                continue
            }
            cur.append(ch)
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    func parseCurl(_ text: String) throws -> [String: Any] {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw NSError(domain: "byd", code: 1, userInfo: [NSLocalizedDescriptionKey: "內容是空的"])
        }
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.replacingOccurrences(of: "\\\r\n", with: " ")
            .replacingOccurrences(of: "\\\n", with: " ")
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
        if s.lowercased().hasPrefix("curl ") { s = String(s.dropFirst(5)) }
        let parts = shellSplit(s)
        var url: String?
        var method: String?
        var headers: [String: String] = [:]
        var body: String?
        var i = 0
        func next() -> String { i += 1; return i < parts.count ? parts[i] : "" }
        while i < parts.count {
            let a = parts[i]
            if a == "-H" || a == "--header" {
                let line = next()
                if let p = line.firstIndex(of: ":") {
                    headers[String(line[..<p]).trimmingCharacters(in: .whitespaces)] = String(line[line.index(after: p)...]).trimmingCharacters(in: .whitespaces)
                }
            } else if a == "-X" || a == "--request" {
                method = next().uppercased()
            } else if ["-d", "--data", "--data-raw", "--data-binary", "--data-ascii", "--data-urlencode"].contains(a) {
                let v = next()
                if a == "--data-urlencode" { body = (body ?? "") + (body == nil ? "" : "&") + v }
                else { body = (body ?? "") + v }
                if method == nil { method = "POST" }
            } else if a == "-b" || a == "--cookie" {
                headers["Cookie"] = next()
            } else if a == "-A" || a == "--user-agent" {
                headers["User-Agent"] = next()
            } else if a.hasPrefix("http://") || a.hasPrefix("https://") {
                url = a
            }
            i += 1
        }
        guard let u = url, !u.isEmpty else {
            throw NSError(domain: "byd", code: 2, userInfo: [NSLocalizedDescriptionKey: "找不到 http(s) 開頭的 URL，請確認複製了完整的 cURL 指令"])
        }
        return ["url": u, "method": method ?? (body != nil ? "POST" : "GET"), "headers": headers, "body": body ?? NSNull()]
    }

    func curlSummary(_ text: String) throws -> [String: Any] {
        let p = try parseCurl(text)
        let u = URL(string: p["url"] as! String)!
        let h = p["headers"] as? [String: String] ?? [:]
        let b = p["body"] as? String ?? ""
        return [
            "url": String((p["url"] as! String).prefix(180)),
            "host": u.host ?? "",
            "method": p["method"] as! String,
            "header_names": h.keys.sorted(),
            "has_body": !b.isEmpty,
            "body_len": b.count
        ]
    }

    private func fill(_ text: String) -> String {
        let ws = loadConfig()["watch_session"] as? [String: Any] ?? [:]
        let map: [String: String] = [
            "{{encryToken}}": ws["encryToken"] as? String ?? "",
            "{{signToken}}": ws["signToken"] as? String ?? "",
            "{{identifier}}": ws["identifier"] as? String ?? "",
            "{{vin}}": ws["vin"] as? String ?? "",
            "{{date}}": today(),
            "{{timestamp}}": String(Int(Date().timeIntervalSince1970)),
            "{{timestamp_ms}}": String(Int(Date().timeIntervalSince1970 * 1000))
        ]
        var s = text
        for (k, v) in map { s = s.replacingOccurrences(of: k, with: v) }
        return s
    }

    private func parseTemplate(_ key: String) throws -> [String: Any] {
        let raw = template(key)
        if raw.isEmpty {
            throw NSError(domain: "byd", code: 3, userInfo: [NSLocalizedDescriptionKey: "尚未匯入「\(key)」的 cURL 模板"])
        }
        var p = try parseCurl(raw)
        p["url"] = fill(p["url"] as! String)
        if var h = p["headers"] as? [String: String] {
            for (k, v) in h { h[k] = fill(v) }
            p["headers"] = h
        }
        if let b = p["body"] as? String, !b.isEmpty { p["body"] = fill(b) }
        return p
    }

    // ------------------------------------------------------------ HTTP（同步，UI 層用 async 包裹）
    private func http(_ spec: [String: Any]) -> [String: Any] {
        let t0 = Date()
        var out: [String: Any] = ["url": spec["url"] as? String ?? ""]
        guard let url = URL(string: spec["url"] as? String ?? "") else {
            return ["ok": false, "http_status": 0, "body_preview": "", "error": "網址格式錯誤", "elapsed_ms": 0]
        }
        var req = URLRequest(url: url)
        req.httpMethod = spec["method"] as? String ?? "GET"
        req.timeoutInterval = 15
        if let h = spec["headers"] as? [String: String] {
            for (k, v) in h {
                if k.lowercased() != "content-length" && k.lowercased() != "host" { req.setValue(v, forHTTPHeaderField: k) }
            }
        }
        if let b = spec["body"] as? String, !b.isEmpty { req.httpBody = b.data(using: .utf8) }
        let sem = DispatchSemaphore(value: 0)
        var status = 0
        var preview = ""
        var err: String?
        URLSession.shared.dataTask(with: req) { data, resp, error in
            if let e = error { err = e.localizedDescription }
            else if let r = resp as? HTTPURLResponse {
                status = r.statusCode
                let d = data ?? Data()
                preview = String(data: d.prefix(600), encoding: .utf8) ?? ""
            }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 20)
        out["ok"] = (200..<400).contains(status)
        out["http_status"] = status
        out["body_preview"] = preview
        out["elapsed_ms"] = Int(Date().timeIntervalSince(t0) * 1000)
        if let e = err { out["error"] = e }
        return out
    }

    @discardableResult
    func replay(_ key: String) -> [String: Any] {
        let demo = loadConfig()["demo_mode"] as? Bool ?? true
        if demo {
            log("request", "demo", "演示模式：略過真實請求（\(key)）")
            return ["ok": true, "http_status": 0, "body_preview": "（演示模式，未發送真實請求）", "elapsed_ms": 0, "url": "", "demo": true]
        }
        var r: [String: Any]
        do { r = http(try parseTemplate(key)) }
        catch { r = ["ok": false, "http_status": 0, "body_preview": "", "error": error.localizedDescription] }
        r["demo"] = false
        log("request", (r["ok"] as? Bool ?? false) ? "info" : "error", "重放 \(key) -> HTTP \(r["http_status"] as? Int ?? 0)",
            ["http_status": r["http_status"] as? Int ?? 0, "elapsed_ms": r["elapsed_ms"] as? Int ?? 0])
        return r
    }

    // ------------------------------------------------------------ 推送
    @discardableResult
    func push(_ title: String, _ content: String, force: Bool = false) -> [String: Any] {
        let cfg = loadConfig()
        let p = cfg["push"] as? [String: Any] ?? [:]
        if cfg["demo_mode"] as? Bool ?? true {
            log("push", "demo", "演示模式：不發送推送（\(title)）")
            return ["ok": true, "demo": true, "message": "演示模式：未發送任何推送"]
        }
        if !(p["enabled"] as? Bool ?? false) && !force {
            return ["ok": false, "demo": false, "message": "推播未啟用"]
        }
        var spec: [String: Any] = [:]
        do {
            switch p["provider"] as? String ?? "serverchan" {
            case "serverchan":
                let key = secret("push", "serverchan_key")
                if key.isEmpty { throw NSError(domain: "byd", code: 10, userInfo: [NSLocalizedDescriptionKey: "缺少 Server醬 SendKey"]) }
                let host = key.lowercased().hasPrefix("sctp") ? "https://sct.ftqq.com" : verifiedEndpoints["serverchan"]!.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let url = key.lowercased().hasPrefix("sct") ? "\(host)/\(key).send" : "\(host)/send/\(key)"
                spec = ["url": url, "method": "POST", "headers": ["Content-Type": "application/x-www-form-urlencoded"],
                        "body": "title=\(title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")&desp=\(content.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")"]
            case "bark":
                let base = secret("push", "bark_url").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                guard base.hasPrefix("https://api.day.app/") else { throw NSError(domain: "byd", code: 11, userInfo: [NSLocalizedDescriptionKey: "Bark 網址需為 https://api.day.app/ 開頭"]) }
                spec = ["url": base + "/" + (title.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "") + "/" + (content.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""), "method": "GET", "headers": [:]]
            case "wechat":
                let hook = secret("push", "wechat_webhook")
                guard hook.hasPrefix(verifiedEndpoints["wechat"]!) else { throw NSError(domain: "byd", code: 12, userInfo: [NSLocalizedDescriptionKey: "企業微信 Webhook 網址格式不符"]) }
                let body = ["msgtype": "text", "text": ["content": title + "\n" + content]] as [String: Any]
                spec = ["url": hook, "method": "POST", "headers": ["Content-Type": "application/json"],
                        "body": String(data: try! JSONSerialization.data(withJSONObject: body), encoding: .utf8)!]
            case "pushplus":
                let token = secret("push", "pushplus_token")
                if token.isEmpty { throw NSError(domain: "byd", code: 13, userInfo: [NSLocalizedDescriptionKey: "缺少 PushPlus Token"]) }
                let body = ["token": token, "title": title, "content": content] as [String: Any]
                spec = ["url": verifiedEndpoints["pushplus"]!, "method": "POST", "headers": ["Content-Type": "application/json"],
                        "body": String(data: try! JSONSerialization.data(withJSONObject: body), encoding: .utf8)!]
            case "custom":
                let u = secret("push", "custom_url")
                guard u.hasPrefix("http://") || u.hasPrefix("https://") else { throw NSError(domain: "byd", code: 14, userInfo: [NSLocalizedDescriptionKey: "自訂推送 URL 需以 http:// 或 https:// 開頭"]) }
                spec = ["url": u.replacingOccurrences(of: "{title}", with: title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "").replacingOccurrences(of: "{content}", with: content.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""), "method": "GET", "headers": [:]]
            default:
                throw NSError(domain: "byd", code: 15, userInfo: [NSLocalizedDescriptionKey: "未知的推送服務"])
            }
        } catch {
            log("push", "error", error.localizedDescription)
            return ["ok": false, "demo": false, "message": error.localizedDescription]
        }
        let r = http(spec)
        log("push", (r["ok"] as? Bool ?? false) ? "info" : "error", "推送" + ((r["ok"] as? Bool ?? false) ? "成功" : "失敗") + "（HTTP \(r["http_status"] as? Int ?? 0)）")
        return ["ok": r["ok"] as? Bool ?? false, "demo": false, "http_status": r["http_status"] as? Int ?? 0,
                "message": r["error"] as? String ?? String((r["body_preview"] as? String ?? "").prefix(180))]
    }

    // ------------------------------------------------------------ 業務
    let demoPoints = 1286
    let demoEnergy = [15, 16, 14, 17, 15, 16, 14]
    let demoFootprints: [[String: Any]] = [
        ["label": "珠海 · 情侶路", "time": "12-20 18:42", "km": 12.4, "soc": 78],
        ["label": "珠海 · 拱北口岸", "time": "12-20 12:10", "km": 6.8, "soc": 84],
        ["label": "珠海 · 前山", "time": "12-19 20:31", "km": 9.1, "soc": 91]
    ]

    @discardableResult
    func checkin(trigger: String = "手動") -> [String: Any] {
        let cfg = loadConfig()
        let demo = cfg["demo_mode"] as? Bool ?? true
        if let rec = todayRecord(), rec["sent"] as? Bool == true {
            return ["ok": true, "skipped": true, "message": "今日已送出過簽到請求，跳過重複送出", "demo": demo, "record": rec]
        }
        let r = replay("checkin")
        let status = demo ? "演示簽到（未發送）" : ((r["ok"] as? Bool ?? false) ? "已送出（未驗證）" : "送出失敗")
        var record: [String: Any] = [
            "date": today(), "type": "checkin", "trigger": trigger, "demo": demo,
            "sent": r["ok"] as? Bool ?? false, "http_status": r["http_status"] as? Int ?? 0, "status": status,
            "detail": r["error"] as? String ?? String((r["body_preview"] as? String ?? "").prefix(200))
        ]
        addHistory(record)
        record["ts"] = now()
        log("checkin", demo ? "demo" : ((r["ok"] as? Bool ?? false) ? "info" : "error"), "\(trigger)簽到：\(status)" + (demo ? "（演示）" : ""))
        if !demo {
            let p = cfg["push"] as? [String: Any] ?? [:]
            if r["ok"] as? Bool ?? false, p["notify_on_success"] as? Bool ?? true {
                push("比亞迪今日已簽", "\(trigger)｜HTTP \(r["http_status"] as? Int ?? 0)｜請求已送出，積分請至官方 App 確認")
            }
            if !(r["ok"] as? Bool ?? false), p["notify_on_failure"] as? Bool ?? true {
                push("比亞迪自動簽到失敗", "\(trigger)｜\(r["error"] as? String ?? "HTTP \(r["http_status"] as? Int ?? 0)")")
            }
        }
        return ["ok": r["ok"] as? Bool ?? false, "skipped": false, "demo": demo,
                "http_status": r["http_status"] as? Int ?? 0, "status": status,
                "message": demo ? "演示模式：未發送真實請求" : ((r["ok"] as? Bool ?? false) ? "請求已送出；回應信封加密，無法驗證積分是否入帳" : (r["error"] as? String ?? "請求失敗")),
                "record": record]
    }

    func snapshot() -> [String: Any] {
        let demo = loadConfig()["demo_mode"] as? Bool ?? true
        var out: [String: Any] = ["ts": now(), "demo": demo]
        out["points"] = demo ? (demoPoints as Any) : NSNull()
        out["energy"] = demo ? demoEnergy : [Int]()
        out["footprints"] = demo ? demoFootprints : [[String: Any]]()
        out["raw"] = [String: Any]()
        if demo {
            out["status"] = ["doors": "四門已關 · 胎壓正常", "charge": "充電槍已連接 · 等待充電", "soc": 78, "ac": "關閉", "gps": "珠海 · 情侶路（演示）"]
            log("snapshot", "demo", "演示模式：回傳假車況資料")
        } else {
            var raw: [String: Any] = [:]
            for k in ["status", "energy", "gps", "points"] {
                let r = replay(k)
                raw[k] = ["http_status": r["http_status"] as? Int ?? 0, "ok": r["ok"] as? Bool ?? false,
                          "preview": String((r["body_preview"] as? String ?? "").prefix(300)), "error": r["error"] as? String ?? ""]
            }
            out["raw"] = raw
            out["status"] = ["note": "回應信封已加密，僅顯示原始摘要；請對照官方 App 判讀"]
        }
        snapshotCache = out
        return out
    }

    func remoteControl(_ action: String, params: [String: Any], confirm: Bool) -> [String: Any] {
        let names = ["ac_on": "空調開啟", "ac_off": "空調關閉", "seat_vent": "座椅通風", "seat_heat": "座椅加熱", "window_vent": "車窗透氣"]
        guard let label = names[action] else { return ["ok": false, "message": "不支援的控車動作"] }
        if !confirm { return ["ok": false, "message": "需要二次確認"] }
        let cfg = loadConfig()
        if cfg["demo_mode"] as? Bool ?? true {
            log("control", "demo", "演示模式：模擬「\(label)」，未下發指令")
            return ["ok": true, "demo": true, "message": "演示模式：模擬「\(label)」，未向車輛下發任何指令"]
        }
        if (cfg["control"] as? [String: Any])?["acknowledged"] as? Bool != true {
            return ["ok": false, "demo": false, "message": "請先在設定中勾選「我了解遠端控車風險」"]
        }
        if template("remote").isEmpty {
            return ["ok": false, "demo": false, "message": "尚未匯入 remote 的 cURL 模板，無法下發"]
        }
        let r = replay("remote")
        log("control", (r["ok"] as? Bool ?? false) ? "info" : "error", "\(label) → HTTP \(r["http_status"] as? Int ?? 0)（僅代表雲端受理）")
        return ["ok": r["ok"] as? Bool ?? false, "demo": false, "http_status": r["http_status"] as? Int ?? 0,
                "message": (r["ok"] as? Bool ?? false) ? "指令已送出，雲端是否受理請看回應與車端狀態" : (r["error"] as? String ?? "下發失敗"),
                "action": label, "params": params]
    }

    @discardableResult
    func resetToday() -> [String: Any] {
        addHistory(["date": today(), "type": "reset", "sent": false, "status": "已重置"])
        log("system", "warn", "已重置今日簽到狀態（便於重新測試）")
        return ["ok": true, "message": "已重置，下次觸發會重新送出；歷史紀錄保留"]
    }

    @discardableResult
    func clearCredentials() -> [String: Any] {
        var patch: [String: Any] = [
            "watch_session": ["encryToken": "", "signToken": "", "identifier": "", "vin": "", "vehicle_brand": ""],
            "account": ["phone": "", "password": "", "enabled": false],
            "curl_templates": Dictionary(uniqueKeysWithValues: templateKeys.map { ($0, "") }),
            "push": ["serverchan_key": "", "bark_url": "", "wechat_webhook": "", "pushplus_token": "", "custom_url": "", "enabled": false],
            "control": ["pin": "", "acknowledged": false],
            "demo_mode": true
        ]
        log("system", "warn", "已清除所有本機憑證 / cURL 模板 / 推送 Key，並切回演示模式")
        return saveConfig(patch)
    }

    func state() -> [String: Any] {
        let cfg = loadConfig()
        var out: [String: Any] = [:]
        out["server_time"] = now()
        out["demo_mode"] = cfg["demo_mode"] as? Bool ?? true
        out["config"] = publicConfig()
        out["api_paths"] = apiPaths
        out["verified_endpoints"] = verifiedEndpoints
        var tpl: [String: Bool] = [:]
        templateKeys.forEach { tpl[$0] = !template($0).isEmpty }
        out["templates"] = tpl
        let rec = todayRecord()
        out["today"] = ["date": today(), "record": rec ?? NSNull(), "done": (rec?["sent"] as? Bool) ?? false]
        out["schedule"] = cfg["schedule"] ?? [String: Any]()
        out["snapshot"] = snapshotCache ?? snapshot()
        out["history"] = readArray(historyKey)
        out["logs"] = readArray(logsKey)
        return out
    }
}
