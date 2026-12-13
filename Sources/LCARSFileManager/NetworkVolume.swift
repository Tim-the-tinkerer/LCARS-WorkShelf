import Foundation

enum NetworkVolume {
    static func isNetworkURL(_ url: URL) -> Bool {
        let keys: Set<URLResourceKey> = [.volumeIsLocalKey, .isUbiquitousItemKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return false }
        if values.isUbiquitousItem == true { return true }
        return values.volumeIsLocal == false
    }
}