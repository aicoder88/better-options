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
    RunLoop.main.run(until: Date().addingTimeInterval(10))
    for (id, info) in driver.hardware.states {
        print(id, info.batteryLabel, "DPI", info.dpi ?? 0, info.speeds.count, "mode", info.mode ?? 0,
              "threshold", info.threshold ?? 0, "Fn", info.fn as Any, "light", info.light as Any,
              "host", info.host as Any, "slots", info.count)
    }
    if driver.hardware.states.isEmpty { print("No MX replies"); exit(3) }
}
