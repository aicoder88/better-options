import Foundation
import IOKit.hid
// Query capabilities only. Never request permissions, divert controls, or change settings.
guard IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted else {
    print("No Input Monitoring access in this context.")
    exit(2)
}
MainActor.assumeIsolated {
    let driver = ThumbButtonDiverter()
    driver.readOnly = true
    driver.start()
    RunLoop.main.run(until: Date().addingTimeInterval(15))
    for (id, info) in driver.hardware.states {
        guard !info.busy && info.hasReading else {
            print(driver.hardware.name(id), "No completed reading")
            continue
        }
        print(driver.hardware.name(id), info.batteryLabel, "DPI", info.dpi as Any, info.speeds.count,
              "mode", info.mode as Any, "threshold", info.threshold as Any, "Fn", info.fn as Any,
              "light", info.light as Any, "host", info.host as Any, "slots", info.count)
    }
    if !driver.hardware.diagnosticPassed { print("Missing or incomplete MX replies"); exit(3) }
}
