# Running Your App on Windows

Build and run your app on Windows, in Windows Terminal or the classic console, and know what differs there.

## Overview

Windows is supported as macOS and Linux are: the same code builds with Swift 6.4 or later, on arm64 and x86_64,
and runs in Windows Terminal and in the classic Windows console (conhost). The whole of TUI works there, the menu bar,
mouse, pictures, the clipboard and the file panels included, and your app needs no `#if os(Windows)` for TUI's sake.

What differs is mostly the terminal's, as it is between Mac and Linux terminals: <doc:TerminalSupport> says what each
of the two Windows terminals can do. This page is about the rest.

## What You Need

- **A swift.org toolchain for Windows**, 6.4 or later, and the Visual Studio Build Tools its installer asks for:
  `winget install Swift.Toolchain`, or the installer from [swift.org](https://www.swift.org/install/windows/).
- **Developer Mode**, in Settings → System → For developers. SwiftPM checks out one of TUI's dependencies,
  `swift-docc-plugin`, with symbolic links in it, and Windows lets a program make one only in Developer Mode or as an
  administrator. Without it, resolving your package fails.
- **A fresh Windows Terminal after installing a toolchain.** Every tab and window of a Windows Terminal that was
  running has the `PATH` it started with, so a program built since stops at launch: "The code execution cannot
  proceed because `swift_StringProcessing.dll` was not found". Quit every window of it, then start it again.

Toolchains of different versions install side by side, each adding itself to your `PATH` and setting `SDKROOT`: the
first on the `PATH` is the one that builds, and `SDKROOT` names the last one installed, so set both for the one you
mean. With two installed, Swift 6.4's default build system stops before building ("platform 'windows' already
registered"). Its older build system still builds: give `--build-system native` to the subcommand, after its name
and before a product's (`swift build --build-system native`, `swift run --build-system native MyApp`, `swift test
--build-system native`), since `swift` itself doesn't take it and what follows the product goes to your program. Or
keep one toolchain installed.

## Shipping

`swift build -c release` leaves `.build\release\MyApp.exe`, with TUI's resource bundle, `TUI_TUIStrings.resources`,
beside it to copy as on Linux (<doc:ShippingAnApp>). The program also needs the Swift runtime's DLLs where Windows
looks for them, beside the `.exe` or on the `PATH`: a machine with the toolchain has them in
`%LOCALAPPDATA%\Programs\Swift\Runtimes\<version>\usr\bin`, and one without needs them shipped with the program, or
swift.org's runtime installed. A program started without them stops before it draws, naming the DLL it couldn't find.

## Keys

TUI reads keys in Windows Terminal through the kitty keyboard protocol, from Windows Terminal 1.25, so it tells
Control-I from Tab and hears every modifier, as in Ghostty. The classic console sends the older encodings, where those
keys look the same, as in Apple's Terminal.

Windows Terminal keeps some chords for its own default bindings, and your app never hears them: among them
Control-Comma (its settings), Control-Minus (its font size), Control-Shift-V (paste), Control-Shift-A, Control-Shift-F,
Control-Tab, Control-Shift-T, Control-Shift-W, Alt-Return (full screen) and Control-Shift with the arrows, Home, End,
Page Up and Page Down (scrolling). TUI doesn't name a key that won't arrive, in the menu bar, the status bar or F1's
list of shortcuts, and names the one that does: Settings… shows F2 there, and undo and redo Control-Z and
Control-Shift-Z. If a shortcut of your own is on one of these chords, give it a second key with
``View/keyboardShortcutFallback(_:)``, and that's the one shown. Someone can rebind any of them in Windows Terminal's
settings, which TUI can't see, so the chord stays bound.

Quitting works as everywhere, with one addition:

- **Control-Q** quits, and **Control-\\** asks first, as on every platform.
- **Control-Break** quits at once, even an app that has stopped responding, after putting the console back as it
  found it. It's what Control-\\ does for a hung app on macOS and Linux.
- **There's no suspending.** Windows has no job control, so Control-Z is only a key (undo, unless your app binds it
  otherwise), and nothing stops the app to give the shell its console.

## Mouse

Clicks, drags, the scroll wheel, the right and middle buttons, Alt with a click and Control with the wheel all reach
the app, in both terminals. Two things don't:

- **Shift with the mouse.** Neither terminal passes Shift on with a click or the wheel. In Windows Terminal a
  Shift-click selects text on the screen instead.
- **The pointer's shape.** Neither terminal lets an app change it, so ``View/pointerStyle(_:)`` and a text field's
  I-beam leave the pointer as it is.

## Clipboard, Links, Notifications

- **Copying** reaches the Windows clipboard directly when you're at the machine the app runs on, whatever its size,
  each line ending in CR LF there and in a line feed inside the app. Over ssh a copy reaches your clipboard only
  through the terminal, which takes up to 24,567 bytes of text, so a larger one is reported as not copied.
- **Links** (``Link``, `openURL`) open in the program Windows has for the link's scheme. A link drawn in the text is
  followed with Control-click in Windows Terminal; the classic console draws it as plain text. A link to a file names
  no host there (`file:///C:/…`), as Windows Terminal refuses one that names a machine, even its own, though a link
  sent over ssh then names the user's machine rather than the server's.
- **Notifications** are drawn in the app, as toasts, in both terminals. One posted to the desktop as well isn't shown
  there: neither terminal posts notifications, and Windows has no tool TUI can post one with, as it does with
  `osascript` on macOS and `notify-send` on Linux.
- **Progress** from ``View/terminalProgress(_:)`` shows as a ring on Windows Terminal's tab and on its taskbar button.

## Settings TUI Reads from Windows

As it reads macOS's and GNOME's, when you're at the machine the app runs on:

- **Language and region**: the display languages and the regional format in Settings → Time & language, for TUI's own
  words and for how dates and numbers are written. Foundation on Windows reads neither, and answers world English
  (`en-001`) whatever was chosen, so TUI asks Windows itself. `LANG` and the other POSIX variables still win where
  they're set, as Git Bash's login shell sets `LANG`.
- **Accessibility**: Animation effects off is reduce motion, Transparency effects off is reduce transparency, and a
  contrast theme is increased contrast (Settings → Accessibility). Windows has nothing for differentiating without
  colour; `TUI_DIFFERENTIATE_WITHOUT_COLOR=1` asks for it (<doc:EnvironmentVariables>).
- **Double-click speed and the text cursor's blink**: two clicks count as a double-click as far apart as the Mouse
  control panel's double-click speed allows (500 ms by default, where TUI's own is 400), and the text cursor blinks
  at the Keyboard control panel's cursor blink rate, or not at all where that is "None", whatever a view asked for. A
  view's ``View/indicatorAnimationSpeed(_:for:)`` still sets its own speed.
- **Folders**: a file panel's Desktop, Documents and Downloads are where Windows keeps them, in OneDrive when its
  backup moved them there, and Applications is Program Files.
- **File names**: a file panel refuses a name Windows would read as something else, such as one with a `:` (which
  names a hidden stream of another file), a `\`, a trailing dot or space, or a device's name such as `CON`. Names
  sort as Explorer sorts them, `item2` before `item10`, and a file's Kind is Windows's word for it, as in Explorer's
  Type column.
- **Shortcuts**: a file panel follows a shortcut (`.lnk`) as it follows a symbolic link. One to a folder opens that
  folder, and one to a file is chosen as that file, unless
  ``View/fileDialogImportsUnresolvedAliases(_:)`` asks for the shortcut itself. A shortcut whose target is gone, or
  one to something with no path such as File Explorer's own, is a file like any other.
- **Pictures**: Windows's own codecs decode them (WIC), so besides PNG, JPEG, GIF and BMP an ``Image`` draws TIFF,
  WebP, HEIC and AVIF, JPEG XL and XR, icons, DDS and camera raw files, turned upright by their orientation, the
  largest of an icon's or a TIFF's images, each where Windows has a codec for it (some, as HEIC's, come as extensions
  from the Microsoft Store). TGA, Radiance HDR, PSD and PNM, which WIC does not read, are decoded by TUI's own
  decoder. A GIF and an animated WebP play, and an APNG shows its first image, as elsewhere off Apple platforms.
- **The classic console's window**: TUI measures its cell, in the window's pixels and at its display's scale, so a
  picture keeps its shape in a font narrower than Consolas, such as Cascadia Mono, and an ``Image`` that isn't
  `.resizable()` takes its natural size, as in Apple's Terminal. Windows Terminal doesn't say how big its cell is, so
  there such a picture fits the space it's offered.
- **The console's colours**: the classic console doesn't answer the questions TUI asks a terminal about its colours,
  so TUI reads them from the console itself, and takes a light profile as light. Windows Terminal answers them.

## Where Things Are Kept

Settings saved with `@AppStorage` go to `%APPDATA%\<your app's name>`, and settings shared by every TUI program to
`%APPDATA%\TUI\defaults.json` (<doc:StateManagement>). `APPDATA` is set by Windows; <doc:EnvironmentVariables> lists
what changes either.

## Running Another Program

``EnvironmentValues/handOffTerminal`` runs a program in the app's own console, as on macOS and Linux, and gives the
console back to the app when it ends. While it runs, Control-C and Control-Break go to it, not to the app. Windows has
no signals, so how it ended is its exit code alone.

## Things to Know as a Developer

- **`AttributedString.runs` doesn't link on Windows** with Swift 6.3.3. Code that touches it, even
  `string.runs.count`, fails to link with an undefined `BigString.Index` symbol: a gap in the Foundation that ships
  with the toolchain, not in TUI.
  `Text` draws an `AttributedString` without it, so only your own use of `runs` is affected; walk the string's
  characters, or a range's attributes, instead.
- **A thread's stack is 1 MiB on Windows**, where macOS and Linux give the main thread 8. TUI draws every frame on a
  stack of its own of 8 MiB, so a deep view tree draws as it does elsewhere; very deep recursion in your own code,
  outside a view's `body`, has the smaller stack to work with.
- **Kept output is the C library's.** While the app runs, TUI keeps what it writes to standard output and standard
  error rather than letting it over the screen (`TUI_CAPTURE_OUTPUT`, <doc:EnvironmentVariables>). On Windows that is
  `print`, the C library's `stdout` and `stderr`, and anything written to the standard error handle. A write to the
  standard output handle itself, such as `FileHandle.standardOutput`'s, still reaches the console, which TUI draws on
  through that handle, and so does a program the app starts that is given it.
- **Tests run with `swift test`**, as elsewhere. Swift Testing runs a `@MainActor` test on a worker thread there, not
  on the process's main thread.

## See Also

- <doc:TerminalSupport>
- <doc:KeyboardShortcuts>
- <doc:ScenesAndQuitting>
- <doc:ShippingAnApp>
