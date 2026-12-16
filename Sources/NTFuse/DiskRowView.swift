import SwiftUI

struct DiskRowView: View {
    let disk: NTFSDisk
    let onRefresh: () -> Void
    
    @State private var isLoading: Bool = false
    @State private var statusMessage: String? = nil
    @State private var isError: Bool = false
    @State private var needsFullDiskAccess: Bool = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header Baris: Icon, Nama, dan Badge
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(disk.isWritable ? Color.green.opacity(0.15) : Color.blue.opacity(0.15))
                        .frame(width: 40, height: 40)
                    
                    Image(systemName: disk.isWritable ? "externaldrive.badge.checkmark" : "externaldrive.fill")
                        .font(.system(size: 20))
                        .foregroundColor(disk.isWritable ? .green : .blue)
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(disk.name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    
                    HStack(spacing: 6) {
                        Text(disk.id)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.secondary)
                        
                        Text("•")
                            .font(.system(size: 8))
                            .foregroundColor(.secondary)
                        
                        Text(disk.sizeFormatted)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                }
                
                Spacer()
                
                // Status Badge
                if disk.isWritable {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 6, height: 6)
                        Text("Read & Write")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.green.opacity(0.15))
                    .foregroundColor(.green)
                    .cornerRadius(6)
                } else if disk.isMounted {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 6, height: 6)
                        Text("Read-Only")
                            .font(.system(size: 10, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.15))
                    .foregroundColor(.orange)
                    .cornerRadius(6)
                } else {
                    Text("Unmounted")
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.gray.opacity(0.15))
                        .foregroundColor(.secondary)
                        .cornerRadius(6)
                }
            }
            
            // Detail Kapasitas (jika ter-mount)
            if disk.isMounted && disk.totalBytes > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(
                        value: Double(disk.totalBytes - disk.freeBytes),
                        total: Double(disk.totalBytes)
                    )
                    .progressViewStyle(LinearProgressViewStyle(tint: disk.isWritable ? .green : .blue))
                    
                    HStack {
                        Text("Free: \(disk.freeSpaceFormatted)")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("Total: \(disk.sizeFormatted)")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                    }
                }
            }
            
            // Pesan Status / Error jika ada
            if let msg = statusMessage {
                VStack(alignment: .leading, spacing: 6) {
                    Text(msg)
                        .font(.system(size: 11))
                        .foregroundColor(isError ? .red : .primary)
                    
                    if needsFullDiskAccess {
                        Button(action: {
                            MountManager.openFullDiskAccessSettings()
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "lock.shield.fill")
                                Text("Open Full Disk Access Settings")
                                    .font(.system(size: 11, weight: .medium))
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                    }
                }
                .padding(8)
                .background(isError ? Color.red.opacity(0.08) : Color.blue.opacity(0.08))
                .cornerRadius(6)
            }
            
            // Baris Tombol Aksi
            HStack(spacing: 8) {
                // Tombol Aktifkan Read & Write (Disabled jika sudah ter-mount R/W)
                if disk.isWritable {
                    Button(action: {}) {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle.fill")
                            Text("Read & Write Active")
                                .font(.system(size: 11, weight: .medium))
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(true) // DISABLED karena sudah Write
                    
                    Button(action: { MountManager.shared.openInFinder(disk: disk) }) {
                        HStack(spacing: 4) {
                            Image(systemName: "folder.fill")
                            Text("Open in Finder")
                                .font(.system(size: 11, weight: .medium))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                } else {
                    Button(action: mountRW) {
                        HStack(spacing: 4) {
                            if isLoading {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "pencil.and.outline")
                            }
                            Text("Enable Read & Write")
                                .font(.system(size: 11, weight: .medium))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)
                    .disabled(isLoading)
                    
                    if disk.isMounted {
                        Button(action: { MountManager.shared.openInFinder(disk: disk) }) {
                            HStack(spacing: 4) {
                                Image(systemName: "folder")
                                Text("Open in Finder")
                                    .font(.system(size: 11))
                            }
                        }
                        .buttonStyle(.bordered)
                    }
                }
                
                Spacer()
                
                // Menu Fitur Tambahan (Perbaiki NTFS)
                Menu {
                    Button(action: fixNTFS) {
                        Label("Repair Partition (ntfsfix)", systemImage: "wrench.and.screwdriver")
                    }
                    Button(action: mountRO) {
                        Label("Mount Read-Only (Safe)", systemImage: "eye")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 12))
                }
                .menuStyle(.borderlessButton)
                .frame(width: 24)
                .help("Partition repair options")
                
                // Tombol Unmount (jika sedang ter-mount)
                if disk.isMounted {
                    Button(action: unmount) {
                        HStack(spacing: 3) {
                            Image(systemName: "eject")
                                .font(.system(size: 10))
                            Text("Unmount")
                                .font(.system(size: 11))
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isLoading)
                }
                
                // Tombol Eject Fisik
                Button(action: eject) {
                    Image(systemName: "power")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .help("Safely eject disk (power down the physical drive)")
                .disabled(isLoading)
            }
        }
        .padding(12)
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color(NSColor.separatorColor), lineWidth: 0.5)
        )
    }
    
    private func mountRW() {
        isLoading = true
        statusMessage = "Mounting read & write..."
        isError = false
        needsFullDiskAccess = false
        
        Task {
            do {
                let path = try await MountManager.shared.mountReadWrite(disk: disk)
                statusMessage = "Mounted successfully at \(path)"
                isError = false
                isLoading = false
                needsFullDiskAccess = false
                onRefresh()
                
                try? await Task.sleep(nanoseconds: 500_000_000)
                MountManager.shared.openInFinder(disk: disk)
            } catch {
                let errStr = error.localizedDescription
                if errStr.contains("Operation not permitted") {
                    statusMessage = "Full Disk Access permission is required to read device /dev/\(disk.id). Enable it in System Settings."
                    needsFullDiskAccess = true
                } else {
                    statusMessage = "Failed: \(errStr)"
                    needsFullDiskAccess = false
                }
                isError = true
                isLoading = false
            }
        }
    }
    
    private func mountRO() {
        isLoading = true
        statusMessage = "Mounting read-only..."
        isError = false
        needsFullDiskAccess = false
        
        Task {
            do {
                let path = try await MountManager.shared.mountReadOnly(disk: disk)
                statusMessage = "Mounted successfully at \(path)"
                isError = false
                isLoading = false
                onRefresh()
                
                try? await Task.sleep(nanoseconds: 500_000_000)
                MountManager.shared.openInFinder(disk: disk)
            } catch {
                let errStr = error.localizedDescription
                if errStr.contains("Operation not permitted") {
                    statusMessage = "Full Disk Access permission is required to read device /dev/\(disk.id). Enable it in System Settings."
                    needsFullDiskAccess = true
                } else {
                    statusMessage = "Failed: \(errStr)"
                }
                isError = true
                isLoading = false
            }
        }
    }
    
    private func fixNTFS() {
        isLoading = true
        statusMessage = "Repairing the NTFS partition..."
        isError = false
        
        Task {
            do {
                let msg = try await MountManager.shared.fixNTFS(disk: disk)
                statusMessage = msg
                isError = false
                isLoading = false
                onRefresh()
            } catch {
                statusMessage = "Repair failed: \(error.localizedDescription)"
                isError = true
                isLoading = false
            }
        }
    }
    
    private func unmount() {
        isLoading = true
        statusMessage = "Unmounting..."
        isError = false
        needsFullDiskAccess = false
        
        Task {
            do {
                try await MountManager.shared.unmount(disk: disk)
                statusMessage = "Drive unmounted."
                isError = false
                isLoading = false
                onRefresh()
            } catch {
                statusMessage = "Unmount failed: \(error.localizedDescription)"
                isError = true
                isLoading = false
            }
        }
    }
    
    private func eject() {
        isLoading = true
        statusMessage = "Ejecting disk..."
        isError = false
        needsFullDiskAccess = false
        
        Task {
            do {
                try await MountManager.shared.eject(disk: disk)
                statusMessage = "Disk safely ejected."
                isError = false
                isLoading = false
                onRefresh()
            } catch {
                statusMessage = "Eject failed: \(error.localizedDescription)"
                isError = true
                isLoading = false
            }
        }
    }
}
