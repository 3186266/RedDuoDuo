import Foundation
import CryptoKit
import CommonCrypto

/// 红果播放取流 V5 协议（2026-12 起旧 v3 播放接口普遍返回 HTTP 200 空包）。
/// 播放使用独立匿名设备身份（applog v5 注册，上游约 7 分钟后会软拒绝），
/// 不复用目录/登录身份；签名由 `HGCurrentPlayer.signPlaybackV5` 完成。

struct HGPlaybackV5Identity: Codable {
    let deviceID: String
    let iid: String
    let cdid: String
    let openudid: String
    let registeredAt: Double
    let serverOffsetMS: Int64?

    var age: TimeInterval { Date().timeIntervalSince1970 - registeredAt }
    var isFresh: Bool { age >= -120 && age < HGPlaybackV5.maxAge }
}

enum HGPlaybackV5 {
    static let versionName = "7.4.7.32"
    static let versionCode = "74732"

    /// 播放请求 UA（红果短剧 7.4.7.32，与当前 App 画像一致）。
    static let playerUA = "com.phoenix.read/74732 (Linux; U; Android 16; zh_CN; 25053RT47C; Build/BP2A.250605.031.A3)"
    /// video_tab GET 请求 UA（红果短剧 7.4.7.32）。
    static let tabUA = "com.phoenix.read/74732 (Linux; U; Android 16; zh_CN; 25053RT47C; Build/BP2A.250605.031.A3)"

    /// 实测 2026-12-23：`lf` 节点对漫剧分集返回完整 `video_model_data`，其余节点作为兜底。
    static let tabHosts = [
        "api5-normal-lf.fqnovel.com",
        "api5-normal-sinfonlineb.fqnovel.com",
        "api5-normal-hl.fqnovel.com",
        "api5-normal-sinfonlinea.fqnovel.com",
    ]
    static let tabPath = "/reading/bookapi/video_tab/multi_video_model/v1/"

    static let maxAge: TimeInterval = 5 * 60
    static let storageKey = "redduoduo.playback.v5.identity"

    /// 注册失败时的兜底匿名播放身份（取自 iDuanJu 公开验证身份，不绑定任何账号）。
    static let fallback = HGPlaybackV5Identity(
        deviceID: "1624456208323876",
        iid: "1624456208327972",
        cdid: "91d56f7e-c027-4ce9-9a3c-229d59a13c3b",
        openudid: "56a962410c494bba",
        registeredAt: 0,
        serverOffsetMS: nil
    )

    static func loadSaved() -> HGPlaybackV5Identity? {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let id = try? JSONDecoder().decode(HGPlaybackV5Identity.self, from: data),
              !id.deviceID.isEmpty, !id.iid.isEmpty, !id.cdid.isEmpty, !id.openudid.isEmpty else { return nil }
        return id
    }

    static func save(_ id: HGPlaybackV5Identity) {
        if let data = try? JSONEncoder().encode(id) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    static func signNowMS(identity: HGPlaybackV5Identity) -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000) + (identity.serverOffsetMS ?? 0)
    }

    /// video_tab GET 的完整查询参数（顺序与字段均为上游 V5 协议要求）。
    static func tabPairs(vid: String, identity: HGPlaybackV5Identity) -> [(String, String)] {
        [
            ("aid", "8662"), ("app_name", "novelread"),
            ("version_code", versionCode), ("version_name", versionName),
            ("update_version_code", versionCode), ("manifest_version_code", versionCode),
            ("os", "android"), ("ssmix", "a"), ("channel", "update_64"),
            ("device_platform", "android"), ("device_type", "25053RT47C"), ("device_brand", "Redmi"),
            ("os_version", "16"), ("os_api", "36"), ("ac", "wifi"), ("language", "zh"),
            ("host_abi", "arm64-v8a"),
            ("iid", identity.iid), ("cdid", identity.cdid), ("device_id", identity.deviceID),
            ("video_id", vid), ("video_id_type", "0"), ("device_level", "1"),
            ("need_all_video_definition", "1"), ("need_mp4_align", "0"), ("use_os_player", "0"),
            ("video_platform", "1024"), ("source", "0"), ("from_video_id", ""),
        ]
    }

    // MARK: 匿名播放设备注册（applog v5，AES-128-CBC 信封）

    private static let registerURLs = [
        "https://log5-applog-lf.fqnovel.com/service/2/device_register/?tt_data=a&cronet_version=8d40f833_2026-03-03&ttnet_version=4.2.243.31-douyin&use_store_region_cookie=1",
        "https://log5-applog-hl.fqnovel.com/service/2/device_register/?tt_data=a&cronet_version=8d40f833_2026-03-03&ttnet_version=4.2.243.31-douyin&use_store_region_cookie=1",
    ]
    private static let registerUA = "com.phoenix.read/74332 (Linux; U; Android 16; zh_CN; 25053RT47C; Build/BP2A.250605.031.A3; Cronet/TTNetVersion:04657795 2026-01-23 QuicVersion:c67e9834 2025-09-08)"
    private static let packetSeed: [UInt8] = Bytes.fromHex("4dd4c2e6b83162090e52b3c7a6733ba41cb2462b829ab58a196b39db57177524f49baf7f08e8d68d26a72e37c1a95a2f1f05a51892aef2949732b62a38aadd58") ?? []

    static func register(using session: URLSession) async throws -> HGPlaybackV5Identity {
        let cdid = UUID().uuidString.lowercased()
        let openudid = Bytes.hex(Bytes.random(8))
        let nowMS = Int64(Date().timeIntervalSince1970 * 1000)

        let header: [String: Any] = [
            "app_version_minor": "7.4.3.32", "git_hash": "3a88f4e", "release_build": "b5e187f",
            "not_request_sender": 0, "carrier": "CHINA MOBILE", "mcc_mnc": "46000",
            "rom": "eng.root.20231116.160340", "rom_version": "W528JS release-keys",
            "ipv6_list": [Any](), "sim_region": "cn", "sim_serial_number": [Any](),
            "oaid_may_support": false, "req_id": UUID().uuidString.lowercased(),
            "device_platform": "android",
            "custom": [
                "account_region_src": "fallback", "host_bit": 64,
                "account_region": "cn", "dragon_device_type": "phone",
            ] as [String: Any],
            "pre_installed_channel": "", "apk_first_install_time": nowMS,
            "is_system_app": 0, "sdk_flavor": "china", "guest_mode": 0,
            "display_name": "红果免费短剧", "aid": 8662, "package": "com.phoenix.read",
            "sig_hash": "56a962410c494bbaf0b58dba20cae56f",
            "app_version": "7.4.3.32", "version_code": 74332,
            "manifest_version_code": 74332, "update_version_code": 74332,
            "channel": "update_64", "sdk_version": "3.7.0-rc.34-fanqie-xiaoshuo",
            "sdk_target_version": 29, "os": "Android", "os_version": "16", "os_api": 36,
            "device_model": "25053RT47C", "device_brand": "Redmi", "device_manufacturer": "Redmi",
            "device_category": "phone", "cpu_abi": "arm64-v8a", "density_dpi": 520,
            "display_density": "mdpi", "resolution": "1280x2772", "language": "zh",
            "timezone": 8, "access": "wifi", "region": "CN", "tz_name": "Asia/Shanghai",
            "tz_offset": 28800, "openudid": openudid, "clientudid": UUID().uuidString.lowercased(),
            "cdid": cdid,
        ]
        let bodyObj: [String: Any] = ["magic_tag": "ss_app_log", "header": header, "_gen_time": nowMS]
        let raw = try JSONSerialization.data(withJSONObject: bodyObj, options: [.sortedKeys])
        guard let gz = ManjuAPI.gzipCompress(raw), let packet = ttPacket(gz) else {
            throw ManjuError.registerFailed("播放设备注册压缩失败")
        }
        let stub = Bytes.md5(Array(packet)).map { String(format: "%02X", $0) }.joined()
        var lastFailure = "播放设备注册未返回有效标识"
        for rawURL in registerURLs {
            guard let url = URL(string: rawURL) else { continue }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.httpBody = packet
            req.timeoutInterval = 12
            req.setValue(registerUA, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("application/octet-stream;tt-data=a", forHTTPHeaderField: "Content-Type")
            req.setValue("gzip", forHTTPHeaderField: "log-encode-type")
            req.setValue("8662", forHTTPHeaderField: "x-ss-dp")
            req.setValue(String(nowMS), forHTTPHeaderField: "x-ss-req-ticket")
            req.setValue("4.0.3.cn", forHTTPHeaderField: "x-vc-bdturing-sdk-version")
            req.setValue("101", forHTTPHeaderField: "lc")
            req.setValue("2", forHTTPHeaderField: "sdk-version")
            req.setValue("5051452", forHTTPHeaderField: "passport-sdk-version")
            req.setValue("-8|50:51:59:30:40:47:49:39", forHTTPHeaderField: "x-neptune")
            req.setValue(stub, forHTTPHeaderField: "x-ss-stub")
            do {
                let (data, response) = try await session.data(for: req)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                AppLog.write("PLAYV5 register host=\(url.host ?? "-") status=\(status) bytes=\(data.count)")
                guard status == 200, !data.isEmpty,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    lastFailure = "播放设备注册 HTTP \(status) / \(data.count)B"
                    continue
                }
                if let code = JSONValue.int(json["code"]), code != 0 {
                    lastFailure = "播放设备注册 code=\(code)"
                    continue
                }
                let did = (JSONValue.string(json["device_id_str"]) ?? JSONValue.string(json["device_id"]) ?? "")
                    .trimmingCharacters(in: .whitespaces)
                let iid = (JSONValue.string(json["install_id_str"]) ?? JSONValue.string(json["install_id"]) ?? "")
                    .trimmingCharacters(in: .whitespaces)
                guard !did.isEmpty, did != "0", did.allSatisfy({ $0.isNumber }),
                      !iid.isEmpty, iid != "0", iid.allSatisfy({ $0.isNumber }) else {
                    lastFailure = "播放设备注册未返回有效标识"
                    continue
                }
                var offset: Int64?
                if let serverSec = JSONValue.int(json["server_time"]), serverSec > 1_700_000_000 {
                    let serverMS = serverSec > 1_700_000_000_000 ? Int64(serverSec) : Int64(serverSec) * 1000
                    offset = serverMS - nowMS
                }
                return HGPlaybackV5Identity(deviceID: did, iid: iid, cdid: cdid, openudid: openudid,
                                            registeredAt: Date().timeIntervalSince1970, serverOffsetMS: offset)
            } catch {
                lastFailure = "播放设备注册网络错误 \(error.localizedDescription)"
            }
        }
        throw ManjuError.registerFailed(lastFailure)
    }

    /// SHA512(gzip) 前置 + AES-128-CBC 的信封格式。
    private static func ttPacket(_ gz: Data) -> Data? {
        let salt = Data(Bytes.random(32))
        let saltHash = Data(SHA512.hash(data: salt))
        let material = Data(SHA512.hash(data: saltHash + Data(packetSeed)))
        guard material.count >= 32 else { return nil }
        let key = Array(material.prefix(16))
        let iv = Array(material[16..<32])
        let plain = Array(SHA512.hash(data: gz)) + Array(gz)
        var out = [UInt8](repeating: 0, count: plain.count + kCCBlockSizeAES128)
        var moved = 0
        let status = CCCrypt(
            CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
            key, key.count, iv, plain, plain.count, &out, out.count, &moved
        )
        guard status == kCCSuccess else { return nil }
        var wire = Data([0x74, 0x63, 0x05, 0x10, 0x00, 0x00])
        wire.append(salt)
        wire.append(contentsOf: out[0..<moved])
        return wire
    }
}
