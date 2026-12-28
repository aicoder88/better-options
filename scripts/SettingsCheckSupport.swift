import Foundation

// Both check executables use this fixed 0.2 sample and keep their own results.
// Preserve the old dictation binding and the exact whitespace through a save.
let recoveredSettingsJSON = """
{
  "bindings" : [
    {
      "action" : "volumeUp",
      "deviceID" : "mx-master-3",
      "trigger" : {
        "thumbWheelLeft" : {

        }
      }
    },
    {
      "action" : "volumeDown",
      "deviceID" : "mx-master-3",
      "trigger" : {
        "thumbWheelRight" : {

        }
      }
    },
    {
      "action" : "wisprPTT",
      "deviceID" : "mx-master-3",
      "trigger" : {
        "sideButton" : {

        }
      }
    }
  ],
  "enabled" : true,
  "version" : 1
}
"""

var failures: [String] = []

func expect(_ passed: Bool, _ what: String) {
    if passed {
        print("  ok   \(what)")
    } else {
        print("  FAIL \(what)")
        failures.append(what)
    }
}

func expectEqual<T: Equatable>(_ actual: T, _ wanted: T, _ what: String) {
    if actual == wanted {
        print("  ok   \(what)")
    } else {
        print("  FAIL \(what) — got \(actual), wanted \(wanted)")
        failures.append(what)
    }
}

func finishSettingsChecks() {
    if failures.isEmpty {
        print("\nAll checks passed.")
    } else {
        print("\n\(failures.count) check(s) failed:")
        for failure in failures {
            print("  - \(failure)")
        }
        exit(1)
    }
}
