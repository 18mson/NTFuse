import Foundation

public struct NTFSDisk: Identifiable, Equatable, Sendable {
    public let id: String              // e.g. "disk4s1"
    public let name: String            // e.g. "Seagate Backup Plus Drive"
    public let bsdName: String         // e.g. "/dev/disk4s1"
    public var mountPoint: String?     // e.g. "/Volumes/Seagate Backup Plus Drive"
    public var isMounted: Bool
    public var isWritable: Bool        // true if mounted with R/W
    public var isNTFS3G: Bool          // true if mounted via ntfs-3g / macfuse / fuse-t
    public var totalBytes: Int64
    public var freeBytes: Int64
    public var sizeFormatted: String
    public var freeSpaceFormatted: String

    public var parentDisk: String {
        // e.g. "disk4s1" -> "disk4"
        if let sIndex = id.range(of: "s", options: .backwards)?.lowerBound {
            return String(id[..<sIndex])
        }
        return id
    }

    public init(
        id: String,
        name: String,
        bsdName: String,
        mountPoint: String? = nil,
        isMounted: Bool = false,
        isWritable: Bool = false,
        isNTFS3G: Bool = false,
        totalBytes: Int64 = 0,
        freeBytes: Int64 = 0
    ) {
        self.id = id
        self.name = name
        self.bsdName = bsdName
        self.mountPoint = mountPoint
        self.isMounted = isMounted
        self.isWritable = isWritable
        self.isNTFS3G = isNTFS3G
        self.totalBytes = totalBytes
        self.freeBytes = freeBytes
        
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB, .useTB, .useMB]
        formatter.countStyle = .file
        
        self.sizeFormatted = totalBytes > 0 ? formatter.string(fromByteCount: totalBytes) : "Unknown"
        self.freeSpaceFormatted = freeBytes > 0 ? formatter.string(fromByteCount: freeBytes) : "Unknown"
    }
}
