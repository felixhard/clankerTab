import Foundation
import Security
import CommonCrypto

enum BrowserCookieError: Error, LocalizedError {
    case noKeychainEntry
    case keychainDenied(OSStatus)
    case cookieDBNotFound
    case sqliteFailed(String)
    case noSessionCookie
    case decryptionFailed

    var errorDescription: String? {
        switch self {
        case .noKeychainEntry:    return "Keychain entry not found"
        case .keychainDenied(let s): return "Keychain access denied (status \(s))"
        case .cookieDBNotFound:   return "Browser cookie database not found"
        case .sqliteFailed(let m): return "sqlite3 failed: \(m)"
        case .noSessionCookie:    return "No sessionKey cookie for claude.ai"
        case .decryptionFailed:   return "Cookie decryption failed"
        }
    }
}

struct ChromiumBrowser {
    let displayName: String
    /// Subdir under ~/Library/Application Support/
    let appSupportDir: String
    /// macOS Keychain service name for the storage key.
    let keychainService: String
}

enum BrowserCookies {
    static let supported: [ChromiumBrowser] = [
        ChromiumBrowser(displayName: "Helium",
                        appSupportDir: "net.imput.helium",
                        keychainService: "Helium Storage Key"),
        ChromiumBrowser(displayName: "Google Chrome",
                        appSupportDir: "Google/Chrome",
                        keychainService: "Chrome Safe Storage"),
        ChromiumBrowser(displayName: "Brave",
                        appSupportDir: "BraveSoftware/Brave-Browser",
                        keychainService: "Brave Safe Storage"),
        ChromiumBrowser(displayName: "Arc",
                        appSupportDir: "Arc/User Data",
                        keychainService: "Arc Safe Storage"),
        ChromiumBrowser(displayName: "Microsoft Edge",
                        appSupportDir: "Microsoft Edge",
                        keychainService: "Microsoft Edge Safe Storage"),
    ]

    /// Try each *installed* supported browser in order. Returns the cookie value
    /// and the browser that supplied it. Surfaces the most-specific error.
    static func sessionKey(host: String = "claude.ai", name: String = "sessionKey") throws
        -> (value: String, sourceBrowser: String)
    {
        let installed = supported.filter { browser in
            FileManager.default.fileExists(atPath: cookieDBPath(for: browser).path)
        }
        guard !installed.isEmpty else { throw BrowserCookieError.cookieDBNotFound }

        var firstError: Error?
        for browser in installed {
            do {
                let v = try sessionCookie(host: host, name: name, browser: browser)
                return (v, browser.displayName)
            } catch {
                CTLog.write("BrowserCookies[\(browser.displayName)] error: \(error)")
                if firstError == nil { firstError = error }
            }
        }
        throw firstError ?? BrowserCookieError.noSessionCookie
    }

    private static func cookieDBPath(for browser: ChromiumBrowser) -> URL {
        appSupport()
            .appendingPathComponent(browser.appSupportDir, isDirectory: true)
            .appendingPathComponent("Default", isDirectory: true)
            .appendingPathComponent("Cookies")
    }

    static func sessionCookie(host: String, name: String, browser: ChromiumBrowser) throws -> String {
        let password = try keychainPassword(service: browser.keychainService)
        CTLog.write("BrowserCookies[\(browser.displayName)] keychain ok, len=\(password.count)")
        let dbURL = cookieDBPath(for: browser)
        guard FileManager.default.fileExists(atPath: dbURL.path) else {
            throw BrowserCookieError.cookieDBNotFound
        }

        // Copy the DB to /tmp to avoid Chrome's WAL/lock interactions.
        let tmpURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("ct_cookies_\(UUID().uuidString.prefix(8)).db")
        try? FileManager.default.removeItem(at: tmpURL)
        try FileManager.default.copyItem(at: dbURL, to: tmpURL)
        defer {
            try? FileManager.default.removeItem(at: tmpURL)
            // Also try to remove WAL/SHM sidecars if copyItem grabbed them.
            try? FileManager.default.removeItem(at: tmpURL.appendingPathExtension("wal"))
            try? FileManager.default.removeItem(at: tmpURL.appendingPathExtension("shm"))
        }

        // Try host="<host>" then ".<host>" — Chromium stores either form.
        let hosts = ["\(host)", ".\(host)"]
        for h in hosts {
            let sql = "SELECT hex(encrypted_value) FROM cookies WHERE host_key = '\(h)' AND name = '\(name)' LIMIT 1;"
            let hex = try runSQLite(dbPath: tmpURL.path, query: sql)
            CTLog.write("BrowserCookies[\(browser.displayName)] host=\(h) hex_len=\(hex.count)")
            if !hex.isEmpty, let data = Data(hexEncoded: hex) {
                var plaintext = try decryptChromiumValue(data, password: password)
                // Chromium prepends sha256(host_key) (32 bytes) before the cookie value.
                if plaintext.count > 32 {
                    plaintext = plaintext.dropFirst(32)
                }
                if let str = String(data: plaintext, encoding: .utf8), !str.isEmpty {
                    CTLog.write("BrowserCookies[\(browser.displayName)] decrypted ok, len=\(str.count)")
                    return str
                } else {
                    CTLog.write("BrowserCookies[\(browser.displayName)] decrypt yielded \(plaintext.count) bytes; not utf8")
                }
            }
        }
        throw BrowserCookieError.noSessionCookie
    }

    // MARK: - Keychain

    private static func keychainPassword(service: String) throws -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { throw BrowserCookieError.noKeychainEntry }
        if status != errSecSuccess { throw BrowserCookieError.keychainDenied(status) }
        guard let data = item as? Data, let s = String(data: data, encoding: .utf8) else {
            throw BrowserCookieError.noKeychainEntry
        }
        return s
    }

    // MARK: - sqlite3 shell

    private static func runSQLite(dbPath: String, query: String) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        p.arguments = ["-noheader", dbPath, query]
        let outPipe = Pipe()
        let errPipe = Pipe()
        p.standardOutput = outPipe
        p.standardError = errPipe
        do { try p.run() } catch { throw BrowserCookieError.sqliteFailed("spawn: \(error)") }
        p.waitUntilExit()
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        if p.terminationStatus != 0 {
            let err = errPipe.fileHandleForReading.readDataToEndOfFile()
            throw BrowserCookieError.sqliteFailed(String(data: err, encoding: .utf8) ?? "exit \(p.terminationStatus)")
        }
        return (String(data: outData, encoding: .utf8) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Decrypt (Chromium v10/v11)

    private static func decryptChromiumValue(_ data: Data, password: String) throws -> Data {
        let prefix = String(data: data.prefix(3), encoding: .ascii) ?? ""
        let cipher: Data = (prefix == "v10" || prefix == "v11") ? data.dropFirst(3) : data

        let salt = Data("saltysalt".utf8)
        let key = try pbkdf2HmacSHA1(password: password, salt: salt, iterations: 1003, keyLength: 16)
        let iv = Data(repeating: 0x20, count: 16) // 16 spaces

        return try aes128cbcDecrypt(cipher, key: key, iv: iv)
    }

    private static func pbkdf2HmacSHA1(password: String, salt: Data, iterations: Int, keyLength: Int) throws -> Data {
        var derived = Data(count: keyLength)
        let saltBytes = [UInt8](salt)
        let pwLen = password.utf8.count
        let result: Int32 = password.withCString { pwPtr in
            derived.withUnsafeMutableBytes { d -> Int32 in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    pwPtr, pwLen,
                    saltBytes, saltBytes.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1),
                    UInt32(iterations),
                    d.bindMemory(to: UInt8.self).baseAddress, keyLength
                )
            }
        }
        guard result == kCCSuccess else { throw BrowserCookieError.decryptionFailed }
        return derived
    }

    private static func aes128cbcDecrypt(_ ciphertext: Data, key: Data, iv: Data) throws -> Data {
        let outCapacity = ciphertext.count + kCCBlockSizeAES128
        var outData = Data(count: outCapacity)
        var outLen = 0
        let status = outData.withUnsafeMutableBytes { outBuf -> Int32 in
            iv.withUnsafeBytes { ivBuf in
                key.withUnsafeBytes { keyBuf in
                    ciphertext.withUnsafeBytes { ctBuf in
                        CCCrypt(CCOperation(kCCDecrypt),
                                CCAlgorithm(kCCAlgorithmAES),
                                CCOptions(kCCOptionPKCS7Padding),
                                keyBuf.baseAddress, key.count,
                                ivBuf.baseAddress,
                                ctBuf.baseAddress, ciphertext.count,
                                outBuf.baseAddress, outCapacity,
                                &outLen)
                    }
                }
            }
        }
        guard status == kCCSuccess else { throw BrowserCookieError.decryptionFailed }
        return outData.prefix(outLen)
    }

    // MARK: - Helpers

    private static func appSupport() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
    }
}

extension Data {
    init?(hexEncoded: String) {
        var data = Data(capacity: hexEncoded.count / 2)
        var byte: UInt8 = 0
        var nibble = 0
        for c in hexEncoded.utf8 {
            let v: UInt8
            switch c {
            case 0x30...0x39: v = c - 0x30                 // 0-9
            case 0x41...0x46: v = c - 0x41 + 10            // A-F
            case 0x61...0x66: v = c - 0x61 + 10            // a-f
            case 0x09, 0x0A, 0x0D, 0x20: continue
            default: return nil
            }
            byte = (byte << 4) | v
            nibble ^= 1
            if nibble == 0 { data.append(byte); byte = 0 }
        }
        if nibble != 0 { return nil }
        self = data
    }
}
