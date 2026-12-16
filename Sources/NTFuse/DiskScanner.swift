import Foundation
import AppKit

@MainActor
public class DiskScanner: ObservableObject {
    @Published public var disks: [NTFSDisk] = []
    @Published public var isScanning: Bool = false
    @Published public var lastErrorMessage: String? = nil
    
    private var timer: Timer?
    
    public init() {
        startMonitoring()
    }
    
    isolated deinit {
        timer?.invalidate()
    }
    
    public func startMonitoring() {
        scanDisks()
        // Poll every 3 seconds for disk connect/disconnect changes
        timer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.scanDisks()
            }
        }
    }
    
    public func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }
    
    public func scanDisks() {
        Task.detached(priority: .userInitiated) {
            let detected = Self.fetchNTFSDisks()
            await MainActor.run { [weak self] in
                self?.disks = detected
            }
        }
    }
    
    nonisolated private static func fetchNTFSDisks() -> [NTFSDisk] {
        // 1. Ambil info mount saat ini (baik /dev/disk* maupun fuse-t:* / nfs)
        let (mountsByDev, mountsByPath) = parseMountOutput()
        
        // 2. Jalankan diskutil list -plist
        guard let plistData = runCommand(executable: "/usr/sbin/diskutil", args: ["list", "-plist"]) else {
            return []
        }
        
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any],
              let allDisksAndPartitions = plist["AllDisksAndPartitions"] as? [[String: Any]] else {
            return []
        }
        
        var results: [NTFSDisk] = []
        
        for diskEntry in allDisksAndPartitions {
            if let partitions = diskEntry["Partitions"] as? [[String: Any]] {
                for part in partitions {
                    if let disk = processPartition(part, mountsByDev: mountsByDev, mountsByPath: mountsByPath) {
                        results.append(disk)
                    }
                }
            } else {
                if let disk = processPartition(diskEntry, mountsByDev: mountsByDev, mountsByPath: mountsByPath) {
                    results.append(disk)
                }
            }
        }
        
        return results
    }
    
    nonisolated private static func processPartition(
        _ part: [String: Any],
        mountsByDev: [String: MountInfo],
        mountsByPath: [String: MountInfo]
    ) -> NTFSDisk? {
        guard let devId = part["DeviceIdentifier"] as? String else { return nil }
        let content = part["Content"] as? String ?? ""
        let bsdName = "/dev/\(devId)"
        
        // Cek apakah partisi bertipe NTFS
        var isNTFS = content.lowercased().contains("ntfs")
        var volName = part["VolumeName"] as? String ?? ""
        var totalSize = (part["Size"] as? NSNumber)?.int64Value ?? 0
        var mountPoint = part["MountPoint"] as? String
        var isWritable = false
        var isNTFS3G = false
        var freeBytes: Int64 = 0
        
        // Jika content adalah "Microsoft Basic Data", verifikasi dengan diskutil info
        if !isNTFS && (content == "Microsoft Basic Data" || content.isEmpty) {
            if let info = getDiskInfo(devId: devId) {
                if let fs = info["FilesystemType"] as? String, fs.lowercased().contains("ntfs") {
                    isNTFS = true
                } else if let fsName = info["FilesystemName"] as? String, fsName.lowercased().contains("ntfs") {
                    isNTFS = true
                }
                if isNTFS {
                    if volName.isEmpty {
                        volName = info["VolumeName"] as? String ?? ""
                    }
                    if totalSize == 0 {
                        totalSize = (info["TotalSize"] as? NSNumber)?.int64Value ?? 0
                    }
                    if mountPoint == nil {
                        mountPoint = info["MountPoint"] as? String
                    }
                }
            }
        }
        
        guard isNTFS else { return nil }
        
        let cleanName = volName
            .replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "/", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        
        let expectedMountPoint = "/Volumes/\(cleanName)"
        
        // Cocokkan status mount:
        // Prioritas 1: Berdasarkan device bsdName (/dev/disk4s1)
        if let mInfo = mountsByDev[bsdName] {
            mountPoint = mInfo.mountPoint
            isWritable = mInfo.isWritable
            isNTFS3G = mInfo.isNTFS3G
        }
        // Prioritas 2: Berdasarkan path mount point di /Volumes (cocok untuk FUSE-T / macFUSE)
        else if let mInfo = mountsByPath[expectedMountPoint] {
            mountPoint = mInfo.mountPoint
            isWritable = mInfo.isWritable
            isNTFS3G = mInfo.isNTFS3G
        }
        // Prioritas 3: Cari mount info yang mengandung nama volume (fuse-t:/...)
        else {
            for (path, mInfo) in mountsByPath {
                if path.contains(cleanName) || mInfo.device.contains(cleanName) {
                    mountPoint = mInfo.mountPoint
                    isWritable = mInfo.isWritable
                    isNTFS3G = mInfo.isNTFS3G
                    break
                }
            }
        }
        
        // Verifikasi fisik apakah folder mount benar-benar ada di filesystem
        if let mp = mountPoint, FileManager.default.fileExists(atPath: mp) {
            // Jika terpasang lewat ntfs-3g / fuse-t, pastikan isWritable bernilai true
            if isNTFS3G {
                isWritable = true
            }
        } else {
            mountPoint = nil
            isWritable = false
            isNTFS3G = false
        }
        
        let isMounted = (mountPoint != nil && !mountPoint!.isEmpty)
        
        if let mp = mountPoint, isMounted {
            if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: mp),
               let free = attrs[.systemFreeSize] as? NSNumber {
                freeBytes = free.int64Value
            }
        }
        
        let displayName = volName.isEmpty ? "NTFS Drive (\(devId))" : volName
        
        return NTFSDisk(
            id: devId,
            name: displayName,
            bsdName: bsdName,
            mountPoint: mountPoint,
            isMounted: isMounted,
            isWritable: isWritable,
            isNTFS3G: isNTFS3G,
            totalBytes: totalSize,
            freeBytes: freeBytes
        )
    }
    
    private struct MountInfo: Sendable {
        let device: String
        let mountPoint: String
        let isWritable: Bool
        let isNTFS3G: Bool
    }
    
    nonisolated private static func parseMountOutput() -> ([String: MountInfo], [String: MountInfo]) {
        guard let mountData = runCommand(executable: "/sbin/mount", args: []) else { return ([:], [:]) }
        guard let mountStr = String(data: mountData, encoding: .utf8) else { return ([:], [:]) }
        
        var byDev: [String: MountInfo] = [:]
        var byPath: [String: MountInfo] = [:]
        
        for line in mountStr.components(separatedBy: "\n") {
            let parts = line.components(separatedBy: " on ")
            if parts.count == 2 {
                let dev = parts[0].trimmingCharacters(in: .whitespaces)
                let rest = parts[1]
                if let parenOpen = rest.range(of: " ("), let parenClose = rest.range(of: ")") {
                    let mp = String(rest[..<parenOpen.lowerBound]).trimmingCharacters(in: .whitespaces)
                    let flags = String(rest[parenOpen.upperBound..<parenClose.lowerBound])
                    
                    let isReadOnly = flags.contains("read-only")
                    let isFUSE = flags.contains("ntfs-3g") || flags.contains("osxfuse") || flags.contains("macfuse") || dev.hasPrefix("fuse-t:") || dev.contains("fuse")
                    let isWritable = isFUSE || !isReadOnly
                    
                    let info = MountInfo(
                        device: dev,
                        mountPoint: mp,
                        isWritable: isWritable,
                        isNTFS3G: isFUSE
                    )
                    
                    byDev[dev] = info
                    byPath[mp] = info
                }
            }
        }
        return (byDev, byPath)
    }
    
    nonisolated private static func getDiskInfo(devId: String) -> [String: Any]? {
        guard let data = runCommand(executable: "/usr/sbin/diskutil", args: ["info", "-plist", devId]) else {
            return nil
        }
        return (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
    }
    
    nonisolated private static func runCommand(executable: String, args: [String]) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return data
        } catch {
            return nil
        }
    }
}
