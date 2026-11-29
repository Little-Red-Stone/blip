import Foundation

// MARK: - HTTP API 客户端 + 守护进程管理

struct APIError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

final class API {
    static let shared = API()

    var port: Int = 51775
    var base: URL { URL(string: "http://127.0.0.1:\(port)")! }

    lazy var decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    static func projectDir() -> URL {
        // 从 bundle 位置反推项目目录: .../Blip.app -> 项目根
        let bundle = Bundle.main.bundlePath
        if bundle.hasSuffix(".app") {
            let dir = (bundle as NSString).deletingLastPathComponent
            let candidate = URL(fileURLWithPath: dir)
            if FileManager.default.fileExists(atPath: candidate.appendingPathComponent("main.py").path) {
                return candidate
            }
        }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    }

    // MARK: 请求

    func request<T: Decodable>(_ path: String, body: [String: Any]? = nil) async throws -> T {
        let data = try await raw(path, body: body)
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError(message: "数据解析失败: \(error.localizedDescription)")
        }
    }

    func raw(_ path: String, body: [String: Any]? = nil) async throws -> Data {
        // path 可能自带查询串 (/api/search?q=xx), 不能用 appendingPathComponent (会转义 ?)
        guard let url = URL(string: base.absoluteString + path) else {
            throw APIError(message: "无效地址: \(path)")
        }
        var req = URLRequest(url: url)
        // AI 向导可能需要数分钟
        if body?["xlong"] != nil { req.timeoutInterval = 600 }
        else if body?["long"] != nil { req.timeoutInterval = 120 }
        else { req.timeoutInterval = 30 }
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw APIError(message: "无效响应") }
            if http.statusCode >= 400,
               let err = try? decoder.decode([String: String].self, from: data),
               let msg = err["error"] {
                throw APIError(message: msg)
            }
            return data
        } catch let e as APIError {
            throw e
        } catch {
            throw APIError(message: "无法连接守护进程 (\(error.localizedDescription))")
        }
    }

    // MARK: 健康检查与守护进程

    func isAlive() async -> Bool {
        guard let url = URL(string: "\(base)/api/sites") else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = 1.5
        return (try? await URLSession.shared.data(for: req)) != nil
    }

    func readPortFile() -> Int? {
        let p = API.projectDir()
            .appendingPathComponent("Library/Application Support/Blip/server.port")
        guard let s = try? String(contentsOf: p, encoding: .utf8) else { return nil }
        return Int(s.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func ensureDaemon() async {
        if let p = readPortFile() { port = p }
        if await isAlive() { return }
        // 优先 launchd 原子重启 (daemon 由 launchd 托管, 避免 spawn 竞态)
        let uid = Darwin.getuid()
        _ = try? Process.runDetached([
            "/bin/launchctl", "kickstart", "gui/\(uid)/dev.xzh.blip.daemon"
        ])
        for _ in 0..<25 {
            try? await Task.sleep(nanoseconds: 400_000_000)
            if let p = readPortFile() { port = p }
            if await isAlive() { return }
        }
        // 兜底: 直接拉起进程
        spawnDaemon()
        for _ in 0..<15 {
            try? await Task.sleep(nanoseconds: 400_000_000)
            if let p = readPortFile() { port = p }
            if await isAlive() { return }
        }
    }

    private func spawnDaemon() {
        let dir = API.projectDir()
        let python = dir.appendingPathComponent(".venv/bin/python").path
        let mainpy = dir.appendingPathComponent("main.py").path
        guard FileManager.default.fileExists(atPath: python) else { return }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: python)
        proc.arguments = [mainpy, "--daemon"]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        proc.standardInput = FileHandle.nullDevice
        do { try proc.run() } catch { }
    }
}
