import Foundation
import ViaduktKit

/// The only part of Viadukt with administrator rights. launchd starts it when the app asks for it, and it ends itself when
/// there is nothing left to do. It has no settings and reads nothing from the user's folders: profile and key come with
/// every start from the app, and only from the app.
@main
enum Main {
    static func main() {
        if CommandLine.arguments.dropFirst().contains("-V") {
            print("ViaduktHelper \(version)")
            return
        }
        guard let team = CodeTrust.ownTeam else {
            FileHandle.standardError.write(Data("ViaduktHelper must be signed with a Developer ID.\n".utf8))
            exit(78)
        }
        let helper = Helper(version: version)
        let listener = NSXPCListener(machServiceName: HelperIdentity.helper)
        listener.setConnectionCodeSigningRequirement(CodeTrust.requirement(identifier: HelperIdentity.app, team: team))
        listener.delegate = helper
        helper.run(listener)
        dispatchMain()
    }

    /// Read once at the start. After an update the file on the disk is newer than the running helper.
    private static let version: String = {
        let info = Bundle.main.infoDictionary ?? [:]
        return "\(info["CFBundleShortVersionString"] as? String ?? "?")r\(info["CFBundleVersion"] as? String ?? "?")"
    }()
}
