# Getting Started

Create a terminal app with TUI, run it, and make it respond to a key press.

## Overview

Still deciding whether TUI suits your app? <doc:ChoosingAFramework> says where it falls short, and which framework to use instead.

You need Swift 6.2 or newer, which on a Mac comes with Xcode 26 or its Command Line Tools. On Windows you need Swift 6.4 or newer, from swift.org (see <doc:RunningOnWindows> for the one setting it needs). Swift's package manager does the rest, so there is nothing else to install. Your app will run on macOS 15 or later, on Linux, and on Windows.

On a Mac, TUI needs the macOS 26 SDK, which comes with Xcode 26 or Command Line Tools 26 (or newer). An older SDK can't build it, even with a newer Swift, and the build stops at once to say so. If you have more than one installed, `xcode-select -p` shows which one `swift` uses. To use Xcode 26's:

```bash
# For every shell:
sudo xcode-select --switch /Applications/Xcode.app
# Or for this shell only:
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
```

If you use the Command Line Tools without Xcode, update them to version 26 in Software Update, or download them from [Apple's developer downloads](https://developer.apple.com/download/all/).

## Create a Package

In a terminal, make a folder for your app and create an executable package in it:

```bash
mkdir MyTUIApp
cd MyTUIApp
swift package init --type executable
```

That writes a `Package.swift` and one source file, `Sources/MyTUIApp/MyTUIApp.swift`.

## Add TUI

Replace everything in `Package.swift` with this:

```swift
// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MyTUIApp",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/wadetregaskis/TUI.git", branch: "main"),
    ],
    targets: [
        .executableTarget(
            name: "MyTUIApp",
            dependencies: ["TUI"]
        ),
    ]
)
```

## Write the App

Open `Sources/MyTUIApp/MyTUIApp.swift`. It holds a small `@main` type that prints "Hello, world!". Your app takes its place, so replace everything in the file with this:

```swift
import TUI

@main
struct MyTUIApp: App {
    var body: some Scene {
        WindowGroup {
            VStack {
                Text("Hello, TUI!")
                    .bold()
                Text("Press Control-Q to quit")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
```

## Run It

```bash
swift run
```

The first run downloads and compiles TUI, which takes a few minutes. Later runs take seconds.

The terminal clears, and your two lines of text appear in the middle of it. Press Control-Q to quit, and the terminal goes back to how it was.

## Count Something

Now give it some state and a button. Replace everything in the file again:

```swift
import TUI

@main
struct MyTUIApp: App {
    var body: some Scene {
        WindowGroup {
            CounterView()
        }
    }
}

struct CounterView: View {
    @State private var count = 0

    var body: some View {
        VStack {
            Text("Count: \(count)")
                .bold()
            Button("Increment") {
                count += 1
            }
        }
    }
}
```

Run it with `swift run` again. The button has the keyboard focus already, because it's the only control on the screen. Press Return or Space to press it, or click it with the mouse, and the count goes up.

If you know SwiftUI, this is the same code you would write there. If you don't, here is how to read it:

- An ``App`` has a `body` of scenes. ``WindowGroup`` is the scene that fills the terminal.
- A ``View`` has a `body` of views. TUI calls it to find out what to draw, and calls it again when something it read has changed.
- `@State` marks a variable that the view keeps between those calls. Changing it redraws the view.
- `.bold()` is a *modifier*: it returns a changed copy of the view it's called on.
- `Button("Increment") { count += 1 }` passes the button a closure, a block of code it runs when pressed.

<doc:NewToSwiftUI> explains each of these, and the rest of SwiftUI's ideas, with examples you can run.

## Quitting

Control-Q quits, wherever the keyboard is, and the status bar and menu bar say so if your app has them.

Control-\\ works too, and because it ends the job in front in a shell, here it asks first. Return or Escape stays. Press it again, or Tab and Return, to quit.

Control-\\ also quits an app that has stopped responding, about two seconds later. Your shell may then print `Quit: 3`, which only says how the app ended.

Control-C doesn't quit. It copies what's selected, and otherwise does nothing unless your app gives it a job.

Your app gets those keys first, so anything it binds them to wins. <doc:ScenesAndQuitting> shows how to warn about unsaved work, and <doc:KeyboardShortcuts#Quitting> how to change all of this.

## Next

- <doc:NewToSwiftUI>, if you've never used SwiftUI
- <doc:ComingFromSwiftUI>, if you already know SwiftUI
- <doc:StateManagement>, to keep and share your app's data
- <doc:CollectionViews>, to show rows of data
- <doc:Controls>, for every button, field, toggle and picker
- <doc:TestingYourApp>, to test your views
