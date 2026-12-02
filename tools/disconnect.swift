// 開発用：いまつながっている Sidecar をすべて切断する（PadLinker の自動接続を試すため）
import Foundation
dlopen("/System/Library/PrivateFrameworks/SidecarCore.framework/SidecarCore", RTLD_NOW)
let cls = NSClassFromString("SidecarDisplayManager") as! NSObject.Type
let mgr = cls.perform(NSSelectorFromString("sharedManager")).takeUnretainedValue() as! NSObject
typealias Fn = @convention(c) (NSObject, Selector, NSObject, @escaping @convention(block) (NSError?) -> Void) -> Void
let s = NSSelectorFromString("disconnectFromDevice:completion:")
let f = unsafeBitCast(mgr.method(for: s), to: Fn.self)
var pending = 0
for d in mgr.value(forKey: "connectedDevices") as! [NSObject] { pending += 1; f(mgr, s, d) { e in print("disconnect", e == nil ? "OK" : "\(e!)"); pending -= 1 } }
let t = Date(); while pending > 0 && Date().timeIntervalSince(t) < 20 { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
