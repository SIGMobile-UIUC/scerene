//
//  ContentView.swift
//  Scerene
//
//  Created by John on 11/3/26.
//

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

struct ContentView: View {
    var body: some View {
        var cmd: String {
            #if os(macOS)
                "⌘"
            #elseif os(Windows)
                "Ctrl"
            #elseif os(Linux)
                "Ctrl"
            #endif
        }
        Text("What are we doing today, ari?")
            .font(.largeTitle)
            .emphasized()
            .padding();
        HStack {
            Text("\(cmd) + N")
            Text("Create a new file")
        }
            .foregroundColor(Color.themeLink);
        HStack {
            Text("\(cmd) + O")
            Text("Open a file")
        }
            .foregroundColor(Color.themeLink);
    }
}
