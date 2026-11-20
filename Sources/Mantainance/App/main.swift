// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Argomenti di avvio per i test automatici (vedi SelfTest.swift):
//   --selftest              letture di monitor e rete, scansioni senza rimuovere nulla
//   --fixture-test          pulizia e disinstallazione vere, ma solo dentro MANTAINANCE_FIXTURE_HOME
//   --snapshot <cartella>   immagini delle quattro sezioni (--dark: modalità scura)
let args = CommandLine.arguments
if let i = args.firstIndex(of: "--fda-check"), i + 1 < args.count {
    // Diagnosi dell'accesso completo al disco, dal processo dell'app (con i suoi permessi).
    var lines = ["bundle \(Bundle.main.bundlePath)", "isGranted \(FullDiskAccess.isGranted)",
                 "newProcesses \(FullDiskAccess.isGrantedForNewProcesses())"]
    for path in FullDiskAccess.probePaths {
        let exists = FileManager.default.fileExists(atPath: path)
        let fd = open(path, O_RDONLY)
        let err = fd < 0 ? String(cString: strerror(errno)) : "ok"
        if fd >= 0 { close(fd) }
        lines.append("\(path) exists=\(exists) open=\(err)")
    }
    for dir in [NSHomeDirectory() + "/Library/Containers", NSHomeDirectory() + "/Library/Application Support/MobileSync",
                NSHomeDirectory() + "/Library/Mail", NSHomeDirectory() + "/Library/Safari"] {
        let r = (try? FileManager.default.contentsOfDirectory(atPath: dir)).map { "ok (\($0.count))" } ?? "denied"
        lines.append("list \(dir): \(r)")
    }
    try? lines.joined(separator: "\n").write(toFile: args[i + 1], atomically: true, encoding: .utf8)
    exit(0)
} else if args.contains("--selftest") {
    MainActor.assumeIsolated { SelfTest.runReadOnly() }
} else if args.contains("--fixture-test") {
    MainActor.assumeIsolated { SelfTest.runFixture() }
} else {
    MantainanceApp.main()
}
