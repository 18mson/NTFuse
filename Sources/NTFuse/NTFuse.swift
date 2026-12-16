import SwiftUI
import AppKit

@main
struct NTFuseApp: App {
    @StateObject private var scanner = DiskScanner()
    @StateObject private var setup = SetupManager()

    var body: some Scene {
        Window("NTFuse", id: "main-window") {
            MenuBarView(scanner: scanner, setup: setup)
                .frame(minWidth: 420, maxWidth: 500, minHeight: 460, maxHeight: 600)
        }
        .windowResizability(.contentSize)
        
        MenuBarExtra {
            MenuBarView(scanner: scanner, setup: setup)
        } label: {
            let hasWritable = scanner.disks.contains { $0.isWritable }
            let hasDisks = !scanner.disks.isEmpty
            
            HStack(spacing: 3) {
                Image(systemName: hasWritable ? "externaldrive.badge.checkmark" : (hasDisks ? "externaldrive.fill" : "externaldrive"))
                if hasDisks {
                    Text("\(scanner.disks.count)")
                        .font(.system(size: 9, weight: .bold))
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}
