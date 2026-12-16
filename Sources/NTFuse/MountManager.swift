import Foundation
import AppKit

final public class MountManager: @unchecked Sendable {
    public static let shared = MountManager()
    
    public enum MountError: LocalizedError {
        case ntfs3gNotFound
        case libfuseNotFound
        case commandFailed(String)
        case invalidDisk
        
        public var errorDescription: String? {
            switch self {
            case .ntfs3gNotFound:
                return "ntfs-3g was not found on this system."
            case .libfuseNotFound:
                return "The FUSE library (/usr/local/lib/libfuse.2.dylib) was not found."
            case .commandFailed(let msg):
                return msg
            case .invalidDisk:
                return "Invalid disk information."
            }
        }
    }
    
    /// Folder Helpers bawaan aplikasi (ntfs-3g, ntfsfix, go-nfsv4, lib/).
    /// Saat aplikasi diinstal lewat .pkg / disalin ke /Applications, semua
    /// dependency sudah ada di sini sehingga user tidak perlu Homebrew.
    public var bundledHelpersDir: String? {
        guard let dir = Bundle.main.url(forResource: "Helpers", withExtension: nil, subdirectory: "Resources") else {
            return nil
        }
        let path = dir.path
        return FileManager.default.fileExists(atPath: path + "/ntfs-3g") ? path : nil
    }

    public var isUsingBundledDriver: Bool { bundledHelpersDir != nil }

    public var ntfs3gBinaryPath: String? {
        if let bundled = bundledHelpersDir {
            return bundled + "/ntfs-3g"
        }
        let candidates = [
            "/opt/homebrew/bin/ntfs-3g",
            "/usr/local/bin/ntfs-3g",
            "/opt/homebrew/sbin/ntfs-3g"
        ]
        return candidates.first { FileManager.default.fileExists(atPath: $0) }
    }

    public var ntfsfixBinaryPath: String? {
        if let bundled = bundledHelpersDir {
            return bundled + "/ntfsfix"
        }
        let candidates = [
            "/opt/homebrew/bin/ntfsfix",
            "/usr/local/bin/ntfsfix"
        ]
        return candidates.first { FileManager.default.fileExists(atPath: $0) }
    }

    /// Path server NFS milik fuse-t (dipakai libfuse-t untuk menjalankan
    /// go-nfsv4). Prioritas: bawaan aplikasi, lalu lokasi sistem dari .pkg.
    public var goNfsv4Path: String? {
        if let bundled = bundledHelpersDir {
            return bundled + "/go-nfsv4"
        }
        let candidates = [
            "/usr/local/bin/go-nfsv4",
            "/Library/Application Support/fuse-t/bin/go-nfsv4"
        ]
        return candidates.first { FileManager.default.fileExists(atPath: $0) }
    }

    /// Baris export untuk script mount: libfuse-t membaca FUSE_NFSSRV_PATH.
    var fuseEnvPrefix: String {
        if let server = goNfsv4Path {
            return "export FUSE_NFSSRV_PATH=\"\(server)\"\n"
        }
        return ""
    }
    
    /// Mount ulang disk NTFS menjadi Read & Write
    public func mountReadWrite(disk: NTFSDisk) async throws -> String {
        guard let ntfs3g = ntfs3gBinaryPath else {
            throw MountError.ntfs3gNotFound
        }
        
        let devPath = disk.bsdName
        let cleanVolName = disk.name
            .replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "/", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        
        let targetMountPoint = "/Volumes/\(cleanVolName)"
        let uid = getuid()
        let gid = getgid()
        let ntfsfixCmd = ntfsfixBinaryPath.map { "\"\($0)\" -d \(devPath) 2>/dev/null || true" } ?? "true"
        
        // Perintah mount lengkap dengan perbaikan flag unsafe dan optimasi buffer big_writes
        let script = """
        \(fuseEnvPrefix)/usr/sbin/diskutil unmount \(devPath) 2>/dev/null || true
        \(ntfsfixCmd)
        /bin/mkdir -p "\(targetMountPoint)"
        "\(ntfs3g)" \(devPath) "\(targetMountPoint)" -o rw,windows_names,auto_xattr,remove_hiberfile,big_writes,noatime,uid=\(uid),gid=\(gid)
        """
        
        try await Task.detached(priority: .userInitiated) {
            try Self.executeWithPrivileges(command: script)
        }.value
        
        return targetMountPoint
    }
    
    /// Mount Read-Only (Aman jika partisi tidak ingin diubah)
    public func mountReadOnly(disk: NTFSDisk) async throws -> String {
        guard let ntfs3g = ntfs3gBinaryPath else {
            throw MountError.ntfs3gNotFound
        }
        
        let devPath = disk.bsdName
        let cleanVolName = disk.name
            .replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "/", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        
        let targetMountPoint = "/Volumes/\(cleanVolName)"
        let uid = getuid()
        let gid = getgid()
        
        let script = """
        \(fuseEnvPrefix)/usr/sbin/diskutil unmount \(devPath) 2>/dev/null || true
        /bin/mkdir -p "\(targetMountPoint)"
        "\(ntfs3g)" \(devPath) "\(targetMountPoint)" -o ro,windows_names,auto_xattr,uid=\(uid),gid=\(gid)
        """
        
        try await Task.detached(priority: .userInitiated) {
            try Self.executeWithPrivileges(command: script)
        }.value
        
        return targetMountPoint
    }
    
    /// Unmount disk secara bersih
    public func unmount(disk: NTFSDisk) async throws {
        let devPath = disk.bsdName
        let mountPoint = disk.mountPoint
        
        var script = """
        /usr/bin/pkill -f "ntfs-3g.*\(disk.id)" 2>/dev/null || true
        """
        
        if let mp = mountPoint {
            script += """
            /sbin/umount -f "\(mp)" 2>/dev/null || /usr/sbin/diskutil unmount "\(mp)" 2>/dev/null || /usr/sbin/diskutil unmount \(devPath)
            """
        } else {
            script += """
            /usr/sbin/diskutil unmount \(devPath)
            """
        }
        
        try await Task.detached(priority: .userInitiated) {
            try Self.executeWithPrivileges(command: script)
        }.value
    }
    
    /// Eject disk fisik secara aman (Mematikan drive fisik /dev/diskX)
    public func eject(disk: NTFSDisk) async throws {
        let parentDev = "/dev/\(disk.parentDisk)"
        let mountPoint = disk.mountPoint
        
        // 1. Unmount paksa titik mount FUSE jika ada
        var unmountPart = ""
        if let mp = mountPoint {
            unmountPart = "/sbin/umount -f \"\(mp)\" 2>/dev/null || true\n"
        }
        
        // 2. Kill driver ntfs-3g pada disk ini agar file handle lepas
        let script = """
        \(unmountPart)
        /usr/bin/pkill -f "ntfs-3g.*\(disk.id)" 2>/dev/null || true
        /usr/bin/pkill -f "ntfs-3g.*\(disk.parentDisk)" 2>/dev/null || true
        /usr/sbin/diskutil unmountDisk force \(parentDev) 2>/dev/null || true
        /usr/sbin/diskutil eject \(parentDev)
        """
        
        try await Task.detached(priority: .userInitiated) {
            try Self.executeWithPrivileges(command: script)
        }.value
    }
    
    /// Jalankan Perbaikan NTFS (ntfsfix) untuk membersihkan dirty flag / hibernate lock
    public func fixNTFS(disk: NTFSDisk) async throws -> String {
        guard let ntfsfix = ntfsfixBinaryPath else {
            throw MountError.commandFailed("ntfsfix was not found.")
        }
        
        let devPath = disk.bsdName
        let script = """
        /usr/sbin/diskutil unmount \(devPath) 2>/dev/null || true
        "\(ntfsfix)" -d \(devPath)
        """
        
        return try await Task.detached(priority: .userInitiated) {
            try Self.executeWithPrivileges(command: script)
            return "NTFS partition repair finished. Dirty flag and journal cleaned."
        }.value
    }
    
    /// Reset dan hentikan proses copy yang macet (pkill ntfs-3g & relaunch Finder)
    public static func resetStuckOperations() async throws {
        let script = """
        /usr/bin/pkill -9 -f ntfs-3g 2>/dev/null || true
        /usr/bin/killall Finder 2>/dev/null || true
        """
        
        try await Task.detached(priority: .userInitiated) {
            try Self.executeWithPrivileges(command: script)
        }.value
    }
    
    /// Buka folder mount di Finder
    public func openInFinder(disk: NTFSDisk) {
        guard let mp = disk.mountPoint else { return }
        let url = URL(fileURLWithPath: mp)
        NSWorkspace.shared.open(url)
    }
    
    /// Buka halaman Pengaturan Sistem Full Disk Access
    public static func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
    
    /// Eksekusi shell script dengan Touch ID / Password administrator menggunakan AppleScript
    static func executeWithPrivileges(command: String) throws {
        let escapedCommand = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        
        let appleScriptSource = "do shell script \"\(escapedCommand)\" with administrator privileges"
        
        var errorDict: NSDictionary?
        guard let appleScript = NSAppleScript(source: appleScriptSource) else {
            throw MountError.commandFailed("Failed to initialize AppleScript.")
        }
        
        appleScript.executeAndReturnError(&errorDict)
        
        if let err = errorDict {
            let errorMsg = err[NSAppleScript.errorMessage] as? String ?? "Operation cancelled or authorization failed."
            throw MountError.commandFailed(errorMsg)
        }
    }
}
