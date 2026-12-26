# Is TUI Right for You?

Weigh TUI against the other terminal frameworks, and pick the one that fits your app.

## Overview

TUI is for writing full-screen terminal apps in Swift, with SwiftUI's API. It's one good way to build a terminal app
among several, and for some apps it's the wrong one. This page starts with where TUI falls short, then says when
another framework would serve you better, and which. Only after that does it say where TUI does well.

What it says about other projects comes from their own repositories, documentation and package registries, checked in
December 2026. They all move quickly, so follow the links before you decide.

## Where TUI Falls Short

- **It hasn't been released.** There's no 1.0, and no release of TUI at all yet. You depend on its `main` branch, and any
  commit can change the public API. Pin a revision in your `Package.swift` if a build has to stay put. Most of the
  projects below have years of releases behind them.
- **Its community is small.** Few apps are built with TUI outside its own repository, there are few people to ask,
  and there are no third-party controls to speak of. Ratatui, Bubble Tea, Textual and Ink each have tens of thousands
  of GitHub stars, and libraries of widgets that other people wrote. With TUI, what isn't built in, you write.
- **No charts.** There's no line chart, bar chart or sparkline. You can draw one with ``Canvas``, whose
  ``CanvasGrain/braille`` grain gives two by four dots a cell, but you draw the axes and scales yourself. Ratatui and
  Terminal.Gui have charts built in, Textual has a sparkline, and Bubble Tea has a third-party chart library.
- **No inline mode.** A TUI app always takes the whole screen, on the terminal's alternate screen, and leaves nothing
  in the scrollback when it quits. A command-line tool that prints a progress line, asks one question, or streams its
  output into the shell's history wants a framework that draws inline: Ink, Bubble Tea, Ratatui, Textual and
  Terminal.Gui all can.
- **No serving to other people.** TUI has nothing like Wish, which serves a Bubble Tea app to anyone who connects
  with `ssh`, or `textual serve`, which puts a Textual app in a web page. Your app can run in a browser as WebAssembly
  (<doc:RunningInABrowser>), but that's a build of its own, one copy runs in each visitor's browser, and it has no
  network, no clipboard and no pictures in pixels.
- **Little for screen readers.** A terminal has no accessibility tree, and TUI doesn't make one: `accessibilityLabel`
  and its relatives don't compile. The most TUI does for a screen reader or a magnifier is keep the terminal's text
  cursor on the focused control, when the person asks for it (<doc:EnvironmentVariables>). It does follow the display
  preferences: less motion, more contrast, cues that don't rest on colour, and no colour at all. Ink's README
  describes basic screen-reader support, built on a subset of ARIA.
- **Not all of SwiftUI.** `ObservableObject` and the rest of Combine aren't watched: on macOS such code compiles, but
  a `@Published` change redraws nothing, so use `@Observable`. There's no `#Preview`, no Swift Charts and no
  SwiftData, and sizes are whole cells, not points. <doc:DifferencesFromSwiftUI> lists what TUI does differently on
  purpose.
- **Swift's costs.** You need Swift 6.2 or later, and on a Mac the macOS 26 SDK, from Xcode 26 or its Command Line
  Tools. Windows needs Swift 6.4, and WebAssembly 6.3. A clean build takes minutes, every change compiles before it
  runs, and there's no hot reload, so the edit-and-run loop is slower than Python's or JavaScript's.
- **Programs are megabytes.** A stripped hello world that depends on the fewest modules came out at about 9 MB on
  macOS with the size trims in <doc:ShippingAnApp#Shipping-Size> when last measured, and one that depends on all of
  `TUI` is larger (<doc:ChoosingProducts>). On Linux and Windows, the Swift runtime and Foundation go with it, linked in
  or shipped beside it (<doc:ShippingAnApp>).

## Choose Something Else When…

**You write Rust, or want to own every frame:** [Ratatui](https://ratatui.rs). Your loop draws each frame and reads
each event, so nothing is hidden from you, and it fits into almost any program, even `no_std` targets. It has charts,
a constraint layout and an inline viewport. Input handling and focus are yours to write.

**You write Go:** [Bubble Tea](https://github.com/charmbracelet/bubbletea), with
[Bubbles](https://github.com/charmbracelet/bubbles) for components and
[Lip Gloss](https://github.com/charmbracelet/lipgloss) for styling. Every change is a message to one `Update`, which
makes behaviour easy to log and test. It draws inline or full-window, and [Wish](https://github.com/charmbracelet/wish)
serves an app over SSH. If you'd rather have a ready-made widget set (forms, tables, trees, a grid layout), look at
[tview](https://github.com/rivo/tview), which K9s is built on.

**You write Python, or want your app in a web page:** [Textual](https://textual.textualize.io). Styles live in CSS,
a development console shows your logs while the app runs, and `textual serve` puts the app in a browser. Its widgets
include a data table, a text area with syntax highlighting and a Markdown viewer, and it has an inline mode. Its
`Pilot` drives an app in tests, and a plugin compares screenshots.

**Your team writes React, or your tool talks in the scrollback:** [Ink](https://github.com/vadimdemedes/ink). It
draws inline by default, `<Static>` keeps finished lines above a live area, and your React knowledge and npm's
packages carry over. Claude Code, Gemini CLI and GitHub Copilot CLI are built with it. Its README documents no mouse
API.

**You write C# or another .NET language:** [Terminal.Gui](https://github.com/gui-cs/Terminal.Gui). Version 2 is
released, runs on Windows, macOS and Linux, has charts, tables, tree views and Markdown, and draws inline or full
screen.

**You write C++:** [FTXUI](https://github.com/ArthurSonzogni/FTXUI). It has no external dependencies, a functional
style much like React's, flexbox and grid layouts, a canvas, and a WebAssembly build. Linux and macOS are its main
targets, and its README thanks contributors for Windows.

**You write C, or want pictures and video first:** [notcurses](https://github.com/dankamongmen/notcurses). It draws
pixels through Sixel, the Kitty graphics protocol and the Linux framebuffer, and plays images and video through FFmpeg
or OpenImageIO. Its releases have slowed: one in December 2026, the one before in October 2025.

**You want SwiftUI-style Swift, and the same views outside the terminal:**
[SwiftTUI](https://github.com/SwiftTUI/swift-tui), a separate project, in public beta. It takes SwiftUI's model too,
needs Swift 6.4, and runs on macOS, Linux, Windows and in the browser. Separate packages embed its apps in SwiftUI on
macOS and iOS, in Android apps, and in web pages, which TUI can't do. Don't confuse it with the older
[SwiftTUI](https://github.com/rensbreur/SwiftTUI), which has had no commits since July 2024. For a widget toolkit in
Swift in the style of Terminal.Gui, there's [TermKit](https://github.com/migueldeicaza/TermKit), which has no
releases.

**You need an API that won't change under you this year:** any framework above with a stable release. Terminal.Gui's
version 2 and Bubble Tea's version 2 are stable, and tview's author tries hard to keep it backwards compatible. TUI promises nothing
until 1.0.

## Where TUI Is Strong

- **SwiftUI's API.** Views, `@State`, `@Observable`, modifiers, the environment, navigation stacks, sheets and
  animation work as they do in SwiftUI, and much SwiftUI code compiles unchanged. What you learn carries over to
  SwiftUI apps on Apple's platforms, and back. Of the frameworks above, only SwiftTUI shares this; Ink's React is the
  nearest relative outside Swift. See <doc:ComingFromSwiftUI>.
- **A lot is built in.** Lists, and tables with sortable columns and outlines. Text fields, and a text editor with
  find, undo and styled text. Forms, toggles, sliders and steppers, and pickers for dates and colours. A menu bar,
  toolbars, sheets, alerts, popovers, notifications, split views, open and save panels, documents and a settings
  window. Each comes with its keys, its mouse handling and its look, and follows the theme.
- **Keyboard first, with the mouse as well.** Every control joins the Tab order by itself and is drawn as focused
  when it has the focus, and F1 lists every shortcut the app has (<doc:FocusSystem>). Every control also takes clicks,
  scrolling and dragging with no code of yours. Ratatui and Bubble Tea leave focus to you, and Ink leaves the mouse.
- **Terminals, as they really are.** TUI works out at launch what the terminal can do, and uses the best of it:
  pictures in real pixels through the Kitty graphics protocol or Sixel, the Kitty keyboard protocol, and
  millions of colours, each falling back quietly where it's missing. <doc:TerminalSupport> says what works in which
  terminal.
- **One app, four places.** The same code runs on macOS, Linux and Windows, in Windows Terminal and in the classic
  Windows console, with no `#if` for TUI's sake, and in a browser as WebAssembly (<doc:RunningOnWindows>,
  <doc:RunningInABrowser>).
- **Tests that drive the app.** ``TestApp`` presses keys, clicks, advances a test clock and reads the screen, styles
  included, in an ordinary unit test with no terminal (<doc:TestingYourApp>).
- **Stray output stays off the screen.** A `print` in your code, or a library's logging, is kept while the app runs,
  shown in View ▸ Message Log, and written out under the shell's prompt when the app quits.
- **The finishing touches.** TUI's own words come in seven languages, and your app can follow the person's language
  as it changes (<doc:Localization>). Settings persist, windows come back where they were, and the person running
  your app can ask for less motion or more contrast without your code doing a thing.
- **A native program.** Nothing to install where it runs: no interpreter and no Node.js. TUI is MIT-licensed, as are
  all the frameworks above but notcurses, which is Apache 2.0.

## At a Glance

Checked in December 2026, against each project's own pages. "Latest" is the newest stable release at the time.

| Framework | Language | Model | Platforms | Licence | Latest | Stands out for |
|---|---|---|---|---|---|---|
| TUI | Swift 6.2+ | SwiftUI: views from state | macOS, Linux, Windows, browser | MIT | None yet | SwiftUI's API, built-in controls, focus |
| [SwiftTUI](https://github.com/SwiftTUI/swift-tui) | Swift 6.4+ | SwiftUI: views from state | macOS, Linux, Windows, browser | MIT | 0.27.0, December 2026 (beta) | Hosts in SwiftUI, Android and the web |
| [Ratatui](https://ratatui.rs) | Rust | Immediate mode: you draw each frame | macOS, Linux, Windows | MIT | 0.30.2, June 2026 | Control, charts, `no_std` |
| [Bubble Tea](https://github.com/charmbracelet/bubbletea) | Go | Elm architecture: messages and `Update` | Not stated; has Windows code | MIT | 2.3.0, December 2026 | Inline output, SSH with Wish, ecosystem |
| [tview](https://github.com/rivo/tview) | Go | Retained widgets | Not stated; built on tcell | MIT | 0.42.0, August 2025 | Ready-made forms, tables and trees |
| [Textual](https://textual.textualize.io) | Python | Retained widgets, CSS | macOS, Linux, Windows | MIT | 8.2.8, June 2026 | CSS, devtools, serving to a browser |
| [Ink](https://github.com/vadimdemedes/ink) | JavaScript, Node.js 22+ | React components | Not stated | MIT | 8.0.0, October 2026 | React, inline output |
| [Terminal.Gui](https://github.com/gui-cs/Terminal.Gui) | C# and .NET | Retained widgets | macOS, Linux, Windows | MIT | 2.6.0, November 2026 | .NET, charts, inline or full screen |
| [FTXUI](https://github.com/ArthurSonzogni/FTXUI) | C++ | Functional, React-like | Linux and macOS first; Windows, browser | MIT | 7.0.3, August 2026 | No dependencies |
| [notcurses](https://github.com/dankamongmen/notcurses) | C | Planes, with widgets | Linux, BSD, macOS, Windows | Apache 2.0 | 3.0.18, December 2026 | Pixel graphics and video |

## Coming from Another Framework

If you've chosen TUI and know one of the others, each of these pages maps what you know onto TUI, with the same small
app written in both:

- <doc:ComingFromSwiftUI>
- <doc:ComingFromBubbleTea>
- <doc:ComingFromRatatui>
- <doc:ComingFromTextual>
- <doc:ComingFromInk>
