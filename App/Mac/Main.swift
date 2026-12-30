import Foundation

/// `Viadukt -V` prints the version, `Viadukt --helper …` manages the helper without the interface. Everything else starts the app.
@main
enum Main {
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments.contains("-V") {
            print("Viadukt \(AppVersion.label)")
        } else if arguments.contains("--help") {
            print(
                """
                Viadukt \(AppVersion.label)

                  Viadukt                       opens the app
                  Viadukt --helper status       says whether the helper may run
                  Viadukt --helper register     sets up the helper, macOS asks for approval once
                  Viadukt --helper unregister   removes the helper
                  Viadukt -V                    prints the version
                """)
        } else if arguments.first == "--helper" {
            manageHelper(arguments.dropFirst().first ?? "status")
        } else {
            ViaduktApp.main()
        }
    }

    private static func manageHelper(_ order: String) {
        let service = HelperService()
        do {
            switch order {
            case "status": break
            case "register": try service.register()
            case "unregister": try service.unregisterNow()
            default:
                print("Unknown order: \(order)")
                exit(2)
            }
        } catch {
            print("Failed: \(error.localizedDescription)")
            exit(1)
        }
        print("Helper: \(service.state.rawValue)")
    }
}
