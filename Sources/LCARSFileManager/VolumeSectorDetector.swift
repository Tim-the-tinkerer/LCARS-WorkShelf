import Darwin
import Foundation

enum VolumeSectorDetector {
    static func inspect(url: URL) -> (kind: String, connection: String, isNetwork: Bool) {
        let isNetwork = NetworkVolume.isNetworkURL(url)
        let connection = isNetwork ? "NETWORK" : "LOCAL"
        let kind = sectorKind(for: url, isNetwork: isNetwork)
        return (kind, connection, isNetwork)
    }

    private static func sectorKind(for url: URL, isNetwork: Bool) -> String {
        if isICloudDrive(url) { return "ICLOUD DRIVE" }

        let fileSystem = fileSystemTypeName(for: url.path).lowercased()
        switch fileSystem {
        case "apfs": return "APFS"
        case "smbfs": return "SMB"
        case "exfat": return "EXFAT"
        case "msdos": return "EXFAT"
        case "hfs": return "HFS+"
        case "nfs": return "NFS"
        case "afpfs": return "SMB"
        default:
            if isNetwork { return "SMB" }
            if fileSystem.isEmpty { return "APFS" }
            return fileSystem.uppercased()
        }
    }

    private static func isICloudDrive(_ url: URL) -> Bool {
        let keys: Set<URLResourceKey> = [.volumeLocalizedNameKey, .volumeNameKey, .isUbiquitousItemKey]
        if let values = try? url.resourceValues(forKeys: keys) {
            if values.isUbiquitousItem == true { return true }
            let name = (values.volumeLocalizedName ?? values.volumeName ?? "").lowercased()
            if name.contains("icloud") { return true }
        }
        return url.path.localizedCaseInsensitiveContains("/Library/Mobile Documents")
    }

    private static func fileSystemTypeName(for path: String) -> String {
        var stats = statfs()
        guard path.withCString({ statfs($0, &stats) }) == 0 else { return "" }
        return withUnsafeBytes(of: stats.f_fstypename) { rawBuffer in
            let chars = rawBuffer.bindMemory(to: CChar.self)
            return String(cString: chars.baseAddress!)
        }
    }
}