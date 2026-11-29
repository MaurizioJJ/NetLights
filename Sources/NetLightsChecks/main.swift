import Foundation
import NetLightsCore

// Run with `swift run NetLightsChecks`. Exits non-zero on the first failure.

func status(_ peers: String) -> TailscaleStatus {
    let json = #"{"BackendState":"Running","Peer":{\#(peers)}}"#
    return try! JSONDecoder().decode(TailscaleStatus.self, from: Data(json.utf8))
}

let relayed = #""a":{"HostName":"nas","Online":true,"Active":true,"CurAddr":""}"#
let direct = #""a":{"HostName":"nas","Online":true,"Active":true,"CurAddr":"1.2.3.4:41641"}"#
let idle = #""a":{"HostName":"nas","Online":true,"Active":false,"CurAddr":""}"#

let t0 = Date(timeIntervalSince1970: 0)
var tracker = RelayTracker(grace: 60)
precondition(tracker.update(status(relayed), now: t0).isEmpty, "a new relay is not yet a warning")
precondition(tracker.update(status(relayed), now: t0 + 59).isEmpty, "still inside the grace time")
precondition(tracker.update(status(relayed), now: t0 + 60) == ["nas"], "relayed after the grace time")
precondition(tracker.update(status(direct), now: t0 + 61).isEmpty, "a direct path clears it")
precondition(tracker.update(status(relayed), now: t0 + 70).isEmpty, "the grace time starts again")
var fresh = RelayTracker(grace: 0)
precondition(fresh.update(status(idle), now: t0).isEmpty, "idle peers are ignored")
precondition(tracker.waiting, "a relay inside the grace time is reported as waiting")
tracker.reset()
precondition(tracker.update(status(relayed), now: t0 + 500).isEmpty, "after a reset (sleep) the grace time starts again")
let twins = #""a":{"HostName":"nas","Online":true,"Active":true,"CurAddr":""},"b":{"HostName":"nas","Online":true,"Active":true,"CurAddr":"1.2.3.4:1"}"#
var pair = RelayTracker(grace: 0)
precondition(pair.update(status(twins), now: t0) == ["nas"], "two peers with one host name are kept apart")
let nameless = #""k1":{"Online":true,"Active":true,"CurAddr":""}"#
var unnamed = RelayTracker(grace: 0)
precondition(unnamed.update(status(nameless), now: t0) == ["k1"], "a peer without a host name decodes")
precondition(WiFiBand.ghz2.isWarning && !WiFiBand.ghz5.isWarning && !WiFiBand.ghz6.isWarning)

// The real status from this Mac should decode. Skipped without Tailscale.
let cli = Process()
cli.executableURL = URL(fileURLWithPath: "/Applications/Tailscale.app/Contents/MacOS/Tailscale")
cli.arguments = ["status", "--json"]
let pipe = Pipe()
cli.standardOutput = pipe
if (try? cli.run()) != nil {
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    if let live = try? JSONDecoder().decode(TailscaleStatus.self, from: data) {
        print("live status decodes: \(live.BackendState), \(live.Peer?.count ?? 0) peers")
    } else {
        print("warning: the live Tailscale status did not decode (not fatal)")
    }
}
print("all checks passed")
