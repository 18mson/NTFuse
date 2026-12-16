import SwiftUI

struct MenuBarView: View {
    @ObservedObject var scanner: DiskScanner
    @ObservedObject var setup: SetupManager
    @State private var rescueMessage: String? = nil
    @State private var isResetting: Bool = false
    
    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: "externaldrive.badge.checkmark")
                    .font(.system(size: 16))
                    .foregroundColor(.blue)
                
                VStack(alignment: .leading, spacing: 0) {
                    Text("NTFuse")
                        .font(.system(size: 13, weight: .bold))
                    Text("NTFS Read & Write Manager")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                // Tombol Emergency / Reset jika Finder / Copy macet
                Button(action: resetStuckCopy) {
                    HStack(spacing: 3) {
                        if isResetting {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.counterclockwise.circle")
                        }
                        Text("Reset Stuck")
                            .font(.system(size: 10))
                    }
                }
                .buttonStyle(.bordered)
                .help("Stop stuck copy operations and refresh Finder")
                .disabled(isResetting)
                
                Button(action: { scanner.scanDisks() }) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundColor(.secondary)
                .help("Refresh daftar disk")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color(NSColor.windowBackgroundColor))
            
            if let rMsg = rescueMessage {
                HStack {
                    Text(rMsg)
                        .font(.system(size: 10))
                        .foregroundColor(.blue)
                    Spacer()
                    Button(action: { rescueMessage = nil }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 8))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .background(Color.blue.opacity(0.1))
            }
            
            if setup.needsSetup {
                setupBanner
                Divider()
            }

            // Konten Utama: List Disk atau Empty State
            ScrollView {
                VStack(spacing: 10) {
                    if scanner.disks.isEmpty {
                        emptyStateView
                    } else {
                        ForEach(scanner.disks) { disk in
                            DiskRowView(disk: disk, onRefresh: {
                                scanner.scanDisks()
                            })
                        }
                    }
                }
                .padding(12)
            }
            .frame(maxHeight: 380)
            
            Divider()
            
            // Footer
            HStack {
                HStack(spacing: 5) {
                    Circle()
                        .fill(setup.driverReady ? Color.green : Color.red)
                        .frame(width: 7, height: 7)

                    Text(setup.driverReady
                         ? (setup.usesBundledDriver ? "Driver Ready (bundled with app)" : "Driver Ready (ntfs-3g + fuse-t)")
                         : "Driver Not Ready")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                Button(action: {
                    NSApplication.shared.terminate(nil)
                }) {
                    Text("Quit")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundColor(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(NSColor.windowBackgroundColor))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    private var setupBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "shippingbox.fill")
                    .font(.system(size: 18))
                    .foregroundColor(.blue)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Finish this one-time setup")
                        .font(.system(size: 12, weight: .semibold))

                    Text(setupTitleText)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let msg = setup.installDoneMessage {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text(msg)
                        .font(.system(size: 11))
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.green.opacity(0.1))
                .cornerRadius(6)

                if !setup.isInstalledInApplications {
                    Button(action: { setup.relaunchInstalledCopy() }) {
                        Text("Open from Applications")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                }
            } else {
                if let problem = setup.driverProblem, !setup.isInstalledInApplications || setup.usesBundledDriver {
                    Text(problem)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let err = setup.installError {
                    Text(err)
                        .font(.system(size: 11))
                        .foregroundColor(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button(action: { setup.install() }) {
                    HStack(spacing: 6) {
                        if setup.isInstalling {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text(setup.isInstalling
                             ? "Installing..."
                             : (setup.isInstalledInApplications ? "Prepare Driver" : "Install to Applications & Prepare Driver"))
                            .font(.system(size: 12, weight: .medium))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                .disabled(setup.isInstalling)
            }

            Text("No Homebrew, no internet. One click, then your Mac will ask for the admin password.")
                .font(.system(size: 10))
                .foregroundColor(.secondary)
        }
        .padding(12)
        .background(Color.blue.opacity(0.08))
        .onAppear { setup.refresh() }
    }

    private var setupTitleText: String {
        if setup.isInstalledInApplications {
            return "The app is already in Applications. Only the bundled driver still needs verification."
        }
        return "The app is not installed in Applications yet. Install it permanently and prepare the bundled NTFS driver."
    }

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Image(systemName: "externaldrive.badge.questionmark")
                .font(.system(size: 36))
                .foregroundColor(.secondary)
                .padding(.top, 16)
            
            VStack(spacing: 4) {
                Text("No NTFS Hard Disk Found")
                    .font(.system(size: 12, weight: .semibold))
                
                Text("Plug an external NTFS hard disk into your Mac. It will appear here automatically.")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }
            .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity)
        .background(Color(NSColor.controlBackgroundColor).opacity(0.5))
        .cornerRadius(10)
        .padding(.vertical, 8)
    }
    
    private func resetStuckCopy() {
        isResetting = true
        rescueMessage = "Resetting stuck copy operations and refreshing Finder..."
        
        Task {
            do {
                try await MountManager.resetStuckOperations()
                rescueMessage = "Done. Stuck operations stopped and Finder refreshed."
                isResetting = false
                scanner.scanDisks()
            } catch {
                rescueMessage = "Reset failed: \(error.localizedDescription)"
                isResetting = false
            }
        }
    }
}
