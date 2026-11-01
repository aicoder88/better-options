import Foundation

var failures = 0
func check(_ name: String, _ ok: Bool) {
    print("\(ok ? "  ok  " : "  FAIL") \(name)")
    if !ok { failures += 1 }
}

// A running Handy, however quiet, is never called frozen.
var watch = HandyFreezeWatch()
var usage: UInt64 = 100
var frozen = false
for _ in 0..<20 {
    usage += 1
    frozen = watch.observe(pid: 1, usage: usage) || frozen
}
check("a Handy using a little is not frozen", !frozen)

// A flat reading only counts after enough of them in a row.
watch = HandyFreezeWatch()
check("first reading only sets the baseline", !watch.observe(pid: 1, usage: 500))
check("one silent reading is not enough", !watch.observe(pid: 1, usage: 500))
check("two silent readings are not enough", !watch.observe(pid: 1, usage: 500))
check("three silent readings mean frozen", watch.observe(pid: 1, usage: 500))

// Any activity starts the count again.
watch = HandyFreezeWatch()
_ = watch.observe(pid: 1, usage: 500)
_ = watch.observe(pid: 1, usage: 500)
_ = watch.observe(pid: 1, usage: 500)
_ = watch.observe(pid: 1, usage: 501)
check("activity clears the count", !watch.observe(pid: 1, usage: 501))

// A new Handy starts clean, so a restart cannot trigger another restart.
watch = HandyFreezeWatch()
_ = watch.observe(pid: 1, usage: 500)
_ = watch.observe(pid: 1, usage: 500)
_ = watch.observe(pid: 1, usage: 500)
check("a new Handy is not judged by the old one", !watch.observe(pid: 2, usage: 500))

// A Mac that slept proves nothing.
watch = HandyFreezeWatch()
_ = watch.observe(pid: 1, usage: 500)
_ = watch.observe(pid: 1, usage: 500)
_ = watch.observe(pid: 1, usage: 500)
watch.reset()
check("sleep clears the count", !watch.observe(pid: 1, usage: 500))

print(failures == 0 ? "pass" : "fail \(failures)")
exit(failures == 0 ? 0 : 1)
