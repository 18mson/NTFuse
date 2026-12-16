import Foundation
import AppKit

/// Memeriksa kelengkapan aplikasi dan memasang dirinya sendiri ke
/// /Applications bila aplikasi dibuka dari folder lain (DMG, Downloads, dll).
/// Driver ntfs-3g + fuse-t sudah dibundel di Resources/Helpers, jadi
/// pemasangan ini tidak butuh Homebrew dan tidak butuh internet.
@MainActor
final class SetupManager: ObservableObject {
    @Published var isInstalledInApplications: Bool = false
    @Published var driverReady: Bool = false
    @Published var usesBundledDriver: Bool = false
    @Published var driverProblem: String? = nil
    @Published var isInstalling: Bool = false
    @Published var installError: String? = nil
    @Published var installDoneMessage: String? = nil

    private var hasChecked = false

    /// Banner setup hanya perlu tampil bila aplikasi belum di /Applications
    /// atau driver belum terverifikasi jalan.
    var needsSetup: Bool {
        !isInstalledInApplications || !driverReady
    }

    init() {
        refresh()
    }

    func refresh() {
        isInstalledInApplications = Self.isInApplications(Bundle.main.bundleURL)
        usesBundledDriver = MountManager.shared.isUsingBundledDriver

        let problem = Self.problem(with: MountManager.shared)
        driverReady = problem == nil
        driverProblem = problem
        hasChecked = true
    }

    /// Salin aplikasi ke /Applications (bila belum di sana), pasang symlink
    /// go-nfsv4 sistem bila belum ada, bersihkan quarantine, lalu verifikasi
    /// ntfs-3g bawaan benar-benar bisa jalan di Mac ini.
    func install() {
        guard !isInstalling else { return }
        isInstalling = true
        installError = nil
        installDoneMessage = nil

        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                try Self.performPrivilegedInstall()
                let problem = Self.problem(with: MountManager.shared)
                await MainActor.run {
                    self?.isInstalling = false
                    self?.refresh()
                    if let problem {
                        self?.installError = problem
                    } else {
                        self?.installDoneMessage = "Done. NTFuse is installed in Applications and the driver is ready."
                    }
                }
            } catch {
                await MainActor.run {
                    self?.isInstalling = false
                    self?.installError = (error as? SetupError)?.errorDescription
                        ?? error.localizedDescription
                }
            }
        }
    }

    /// Buka salinan yang terpasang di /Applications, lalu tutup instance ini.
    func relaunchInstalledCopy() {
        let installed = URL(fileURLWithPath: "/Applications/NTFuse.app")
        guard FileManager.default.fileExists(atPath: installed.path),
              installed.path != Bundle.main.bundleURL.path else {
            installError = "The copy in Applications was not found. Try the Install button again."
            return
        }
        NSWorkspace.shared.openApplication(at: installed, configuration: NSWorkspace.OpenConfiguration()) { _, _ in
            DispatchQueue.main.async {
                NSApplication.shared.terminate(nil)
            }
        }
    }

    // MARK: - Pemeriksaan (nonisolated agar tidak memblokir UI)

    enum SetupError: LocalizedError {
        case installFailed(String)

        var errorDescription: String? {
            switch self {
            case .installFailed(let msg):
                return msg
            }
        }
    }

    nonisolated private static func isInApplications(_ bundleURL: URL) -> Bool {
        let path = bundleURL.standardizedFileURL.path
        return path == "/Applications/NTFuse.app"
            || path.hasPrefix("/Applications/")
    }

    /// Kembalikan pesan masalah driver, atau nil bila semua siap.
    nonisolated private static func problem(with manager: MountManager) -> String? {
        guard let ntfs3g = manager.ntfs3gBinaryPath else {
            return "The ntfs-3g driver was not found. Reinstall the app using the Install button above."
        }
        guard manager.goNfsv4Path != nil else {
            return "The fuse-t server (go-nfsv4) was not found. Reinstall the app using the Install button above."
        }
        guard ntfs3gRuns(named: ntfs3g) else {
            if manager.isUsingBundledDriver {
                return "The bundled driver cannot run on this Mac. This Mac probably uses an Intel processor. NTFuse currently supports Apple Silicon (M1 or later) only."
            }
            return "The ntfs-3g driver on this system cannot run. Remove the old Homebrew installation, then click Install."
        }
        return nil
    }

    nonisolated private static func ntfs3gRuns(named path: String) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["--version"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let output = String(data: data, encoding: .utf8) ?? ""
            return process.terminationStatus == 0 && output.contains("ntfs-3g")
        } catch {
            return false
        }
    }

    nonisolated private static func performPrivilegedInstall() throws {
        let srcApp = Bundle.main.bundleURL.path
        var steps: [String] = []

        if !isInApplications(Bundle.main.bundleURL) {
            steps.append("""
            rm -rf "/Applications/NTFuse.app"
            cp -R "\(srcApp)" "/Applications/NTFuse.app"
            """)
        }

        // Server fuse-t di lokasi standar, supaya libfuse-t selalu menemukannya
        // walau FUSE_NFSSRV_PATH tidak ter-set (mis. saat aplikasi dijalankan dari
        // konteks lain di luar MountManager).
        if let bundledServer = Bundle.main.url(forResource: "go-nfsv4", withExtension: nil, subdirectory: "Resources/Helpers")?.path,
           !FileManager.default.fileExists(atPath: "/usr/local/bin/go-nfsv4") {
            steps.append("""
            mkdir -p "/Library/Application Support/fuse-t/bin" /usr/local/bin
            cp "\(bundledServer)" "/Library/Application Support/fuse-t/bin/go-nfsv4-1.0.49"
            chmod +x "/Library/Application Support/fuse-t/bin/go-nfsv4-1.0.49"
            ln -sf "/Library/Application Support/fuse-t/bin/go-nfsv4-1.0.49" "/Library/Application Support/fuse-t/bin/go-nfsv4"
            ln -sf "/Library/Application Support/fuse-t/bin/go-nfsv4-1.0.49" /usr/local/bin/go-nfsv4
            """)
        }

        steps.append("xattr -dr com.apple.quarantine \"/Applications/NTFuse.app\" 2>/dev/null || true")

        let script = steps.joined(separator: "\n")
        do {
            try MountManager.executeWithPrivileges(command: script)
        } catch {
            throw SetupError.installFailed("Installation failed: \(error.localizedDescription)")
        }
    }
}
