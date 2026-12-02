//import AppKit
//import AppKitBackend
#if canImport(AppKitBackend)
import AppKitBackend
#elseif canImport(WinUIBackend)
import WinUIBackend
#endif
import SwiftCrossUI


@main
struct ScereneApp: App {
    var body: some Scene {
        WindowGroup("Scerene") {
            VStack {
                TextField(normal: false).background(Color.black)
                //ContentView()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.themeBackground);
        }

        // WindowGroup("Component Explorer") {
        //     ComponentExplorer()
        // }
        // .defaultSize(width: 900, height: 700)
    }
}

