import Foundation

/// Non-personal context attached to every report so bugs can be reproduced:
/// the app's version and build, the OS version, and the hardware model.
public enum DeviceInfo {
    /// e.g. "1.2 (40)"
    public static var appVersion: String? {
        let info = Bundle.main.infoDictionary
        guard let version = info?["CFBundleShortVersionString"] as? String else { return nil }
        if let build = info?["CFBundleVersion"] as? String, build != version {
            return "\(version) (\(build))"
        }
        return version
    }

    /// e.g. "iOS 26.1" or "macOS 26.0.1"
    public static var osVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let number = v.patchVersion == 0 ? "\(v.majorVersion).\(v.minorVersion)" : "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        #if os(macOS)
        return "macOS \(number)"
        #elseif os(visionOS)
        return "visionOS \(number)"
        #else
        return "iOS \(number)"
        #endif
    }

    /// The hardware model identifier, e.g. "iPhone17,1" or "Mac16,10".
    public static var model: String? {
        #if os(macOS)
        let key = "hw.model"
        #else
        let key = "hw.machine"
        #endif
        var size = 0
        guard sysctlbyname(key, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(key, &buffer, &size, nil, 0) == 0 else { return nil }
        let model = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        // The simulator reports the Mac's architecture; say so instead.
        return model == "arm64" || model == "x86_64" ? "Simulator" : model
    }
}
