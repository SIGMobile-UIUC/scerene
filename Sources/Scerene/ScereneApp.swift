//import AppKit
<<<<<<< HEAD
//import AppKitBackend
=======
import SwiftCrossUI
>>>>>>> tabs_copy
#if canImport(AppKitBackend)
import AppKitBackend
#elseif canImport(WinUIBackend)
import WinUIBackend
#endif
<<<<<<< HEAD
import SwiftCrossUI
=======
>>>>>>> tabs_copy


@main
struct ScereneApp: App {
    var body: some Scene {
        WindowGroup("Scerene") {
            VStack {
                TabbedEditor()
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

