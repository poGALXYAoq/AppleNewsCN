import Cocoa
import Darwin

let application=NSApplication.shared
let packaged=Bundle.main.bundleIdentifier=="local.applenewscn.reader"
application.setActivationPolicy(.accessory)
umask(0o077)
var valid=true
if packaged {
    let fm=FileManager.default
    let root=URL.applicationSupportDirectory.appendingPathComponent("AppleNewsCN")
    try? fm.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
    valid=fm.changeCurrentDirectoryPath(root.path)
}
if valid {try? FileManager.default.createDirectory(atPath:".build",withIntermediateDirectories:true)}
let lockFD=valid ? open(".build/reader.lock",O_CREAT|O_RDWR|O_NOFOLLOW,0o600) : -1
if lockFD>=0 && flock(lockFD,LOCK_EX|LOCK_NB) != 0 {
    if let other=NSRunningApplication.runningApplications(withBundleIdentifier:"local.applenewscn.reader").first(where:{$0.processIdentifier != getpid()}) {other.activate(options:[])}
    else if packaged {
        let alert=NSAlert();alert.messageText="阅读层已在运行";alert.informativeText="请在菜单栏「译」中退出旧版，再重新打开 AppleNewsCN。";alert.runModal()
    }
    exit(0)
}
let owner=MainActor.assumeIsolated{Coordinator()}
MainActor.assumeIsolated {owner.readyWorkspace=valid && lockFD>=0}
application.delegate=owner
application.run()
