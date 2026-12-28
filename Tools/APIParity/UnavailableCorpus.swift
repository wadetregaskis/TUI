//  🖥️ TUI — A Terminal UI framework for Swift
//  UnavailableCorpus.swift
//
//  SwiftUI code that TUI refuses on purpose, each line stating the error it gets.
//  compile_corpus.sh checks this with the compiler's `-verify` mode, which fails on
//  a missing error as well as on an extra one. So it proves that each call reaches
//  its stub (files named *+SwiftUIUnavailable.swift) with the stub's own message
//  and no cascade of others, and it fails when TUI gains the real thing and the
//  stub has to go.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUI

// A line holds a call and its expected error, however long that makes it.
// swiftlint:disable line_length private_swiftui_state

private struct Modifiers: View {
    @State var on = false
    @State var name = ""

    var body: some View {
        VStack {
            Text("a").foregroundColor(.red) // expected-error {{'foregroundColor' has been renamed to 'foregroundStyle(_:)': SwiftUI has deprecated}}
            Text("a").foregroundColor(Color.secondary) // expected-error {{'foregroundColor' has been renamed}}
            Text("a").accentColor(.red) // expected-error {{'accentColor' has been renamed to 'tint(_:)'}}
            Text("a").preferredColorScheme(.dark) // expected-error {{'preferredColorScheme' is unavailable: Set the look of your app}}
            Text("a").cornerRadius(8) // expected-error {{'cornerRadius(_:antialiased:)' is unavailable: A cell has square corners}}
            Text("a").edgesIgnoringSafeArea(.all) // expected-error {{'edgesIgnoringSafeArea' is unavailable: TUI has no safe area}}
            Color.red.ignoresSafeArea() // expected-error {{'ignoresSafeArea(_:edges:)' is unavailable: TUI has no safe area}}
            Text("a").ignoresSafeArea(.keyboard, edges: .bottom) // expected-error {{'ignoresSafeArea(_:edges:)' is unavailable}}
        }
        VStack {
            Text("a").overlay(Text("b"), alignment: .topLeading) // expected-error {{'overlay(_:alignment:)' is unavailable: Put the view in a closure}}
            Text("a").overlay(Circle().stroke(Color.red)) // expected-error {{'overlay(_:alignment:)' is unavailable}}
            Text("a").background(Text("b"), alignment: .leading) // expected-error {{'background(_:alignment:)' is unavailable: Put the view in a closure}}
            Text("a").background(RoundedRectangle(cornerRadius: 8).fill(Color.blue)) // expected-error {{'background(_:alignment:)' is unavailable}}
            Text("a").mask(Rectangle()) // expected-error {{'mask' is unavailable: Put the view in a closure}}
            Text("a").rotationEffect(.degrees(45)) // expected-error {{'rotationEffect(_:anchor:)' is unavailable: A character cell can't be rotated}}
            Text("a").rotation3DEffect(.degrees(45), axis: (x: 0, y: 1, z: 0)) // expected-error {{'rotation3DEffect(_:axis:anchor:anchorZ:perspective:)' is unavailable}}
            Text("a").scaleEffect(1.2) // expected-error {{'scaleEffect(_:anchor:)' is unavailable: A character cell can't be scaled}}
            Text("a").scaleEffect(on ? 1.4 : 1) // expected-error {{'scaleEffect(_:anchor:)' is unavailable}}
            Text("a").scaleEffect(x: 1.2, y: 2) // expected-error {{'scaleEffect(x:y:anchor:)' is unavailable}}
        }
        VStack {
            Text("a").blur(radius: 2) // expected-error {{'blur(radius:opaque:)' is unavailable: A terminal can't blur}}
            Text("a").padding().animation(.easeIn) // expected-error {{'animation' is unavailable: Say which value to watch}}
            Text("a").onChange(of: on) { newValue in print(newValue) } // expected-error {{'onChange(of:perform:)' is unavailable: The closure takes both values}}
            TextField("a", text: $name).disableAutocorrection(true) // expected-error {{'disableAutocorrection' has been renamed to 'autocorrectionDisabled(_:)'}}
            ScrollView(.horizontal, showsIndicators: false) { Text("a") } // expected-error {{'init(_:showsIndicators:content:)' is unavailable: Use ScrollView}}
            Text("a").kerning(1) // expected-error {{'kerning' is unavailable: Every character}}
            Text("a").tracking(1) // expected-error {{'tracking' is unavailable: Every character}}
            Text("a").minimumScaleFactor(0.5) // expected-error {{'minimumScaleFactor' is unavailable: All text in a terminal is one size}}
            Text("a").allowsTightening(true) // expected-error {{'allowsTightening' is unavailable: Every character}}
            Text("a") + Text("b") // expected-error {{'+' is unavailable: Join Text with interpolation}}
        }
        VStack {
            Text("a").font(.system(size: 20)) // expected-error {{'system(size:weight:design:)' is unavailable: A terminal draws all text in one font}}
            Text("a").font(.system(size: 20, weight: .bold)) // expected-error {{'system(size:weight:design:)' is unavailable}}
            Text("a").font(.custom("Menlo", size: 12)) // expected-error {{'custom(_:size:)' is unavailable}}
            Text("a").font(.system(.title, design: .rounded)) // expected-error {{'rounded' is unavailable: The terminal chooses the font}}
            Text("a").font(.system(.title, design: .serif)) // expected-error {{'serif' is unavailable}}
            Image(systemName: "globe").imageScale(.large) // expected-error {{'imageScale' is unavailable: A symbol is one character}}
            Image(systemName: "star").symbolRenderingMode(.hierarchical) // expected-error {{'symbolRenderingMode' is unavailable: A symbol is one character}}
            Text("a").onOpenURL { url in print(url) } // expected-error {{'onOpenURL(perform:)' is unavailable: Nothing can send a URL}}
            Text("a").sensoryFeedback(.success, trigger: on) // expected-error {{'success' is unavailable: A terminal can't make this felt. Use .error or .warning, which ring the terminal's bell, or ring it yourself with @Environment(}}
            Text("a").sensoryFeedback(.selection, trigger: on) // expected-error {{'selection' is unavailable: A terminal can't make this felt}}
            Text("a").sensoryFeedback(.impact, trigger: on) // expected-error {{'impact' is unavailable: A terminal can't make this felt}}
            Text("a").sensoryFeedback(.impact(weight: .light), trigger: on) // expected-error {{'impact(weight:intensity:)' is unavailable: A terminal can't make this felt}}
            Text("a").sensoryFeedback(.impact(flexibility: .soft, intensity: 0.5), trigger: on) // expected-error {{'impact(flexibility:intensity:)' is unavailable: A terminal can't make this felt}}
            Text("a").sensoryFeedback(.levelChange, trigger: on) { _, newValue in newValue } // expected-error {{'levelChange' is unavailable: A terminal can't make this felt}}
            Text("a").sensoryFeedback(trigger: on) { _, _ in .increase } // expected-error {{'increase' is unavailable: A terminal can't make this felt}}
        }
        VStack {
            Text("a").accessibilityLabel("x") // expected-error {{'accessibilityLabel(_:isEnabled:)' is unavailable: A terminal has no accessibility tree}}
            Text("a").accessibilityLabel(Text("x")) // expected-error {{'accessibilityLabel(_:isEnabled:)' is unavailable}}
            Text("a").accessibilityHint("y") // expected-error {{'accessibilityHint(_:isEnabled:)' is unavailable}}
            Text("a").accessibilityValue("3 of 4") // expected-error {{'accessibilityValue(_:isEnabled:)' is unavailable}}
            Text("a").accessibilityHidden(true) // expected-error {{'accessibilityHidden(_:isEnabled:)' is unavailable}}
            Text("a").accessibilityIdentifier("id") // expected-error {{'accessibilityIdentifier(_:isEnabled:)' is unavailable: A terminal has no accessibility tree, so delete this. To name}}
            Text("a").accessibilityAddTraits(.isHeader) // expected-error {{'accessibilityAddTraits' is unavailable}}
            Text("a").accessibilityRemoveTraits([.isButton, .isLink]) // expected-error {{'accessibilityRemoveTraits' is unavailable}}
            Text("a").accessibilityElement(children: .combine) // expected-error {{'accessibilityElement(children:)' is unavailable}}
        }
        VStack {
            Text("a").accessibilityAction { } // expected-error {{'accessibilityAction' is unavailable}}
            Text("a").accessibilityAction(named: "Go") { } // expected-error {{'accessibilityAction(named:_:)' is unavailable}}
            Text("a").accessibilitySortPriority(1) // expected-error {{'accessibilitySortPriority' is unavailable}}
            Text("a").environmentObject(NSObject()) // expected-error {{'environmentObject' is unavailable: TUI watches only @Observable}}
        }
    }
}

private struct Navigation: View {
    @State var on = false

    var body: some View {
        // expected-error@+1 {{'NavigationView' has been renamed to 'NavigationStack': For columns, use NavigationSplitView}}
        NavigationView {
            VStack {
                NavigationLink(destination: Text("d")) { Text("x") } // expected-error {{'init(destination:label:)' is unavailable: Put the destination in a closure}}
                NavigationLink("x", destination: Text("d")) // expected-error {{'init(_:destination:)' is unavailable: Put the destination in a closure}}
                NavigationLink(destination: Text("d"), isActive: $on) { Text("x") } // expected-error {{'init(destination:isActive:label:)' is unavailable: Use NavigationLink(value:)}}
                Text("a").navigationBarTitle("t") // expected-error {{'navigationBarTitle' has been renamed to 'navigationTitle(_:)'}}
                Text("a").navigationBarTitle("t", displayMode: .inline) // expected-error {{'navigationBarTitle(_:displayMode:)' is unavailable}}
                Text("a").navigationBarTitleDisplayMode(.inline) // expected-error {{'navigationBarTitleDisplayMode' is unavailable}}
                Text("a").navigationBarHidden(true) // expected-error {{'navigationBarHidden' is unavailable}}
                Text("a").navigationViewStyle(.stack) // expected-error {{'navigationViewStyle' is unavailable}}
            }
        }
    }
}

private struct Sections: View {
    var body: some View {
        List {
            Section(header: Text("h")) { Text("a") } // expected-error {{'init(header:content:)' is unavailable: Write the header in a closure}}
            Section(footer: Text("f")) { Text("a") } // expected-error {{'init(footer:content:)' is unavailable: Write the footer in a closure}}
            Section(header: Text("h"), footer: Text("f")) { Text("a") } // expected-error {{'init(header:footer:content:)' is unavailable: Write these in closures}}
        }
        .listStyle(.inset(alternatesRowBackgrounds: true)) // expected-error {{'inset(alternatesRowBackgrounds:)' is unavailable: Use .listStyle(.inset)}}
    }
}

private struct Row: Identifiable {
    let id = 0
    let name = ""
}

private struct Tables: View {
    let rows = [Row()]

    var body: some View {
        Table(rows) {
            TableColumn("Name", value: \.name)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true)) // expected-error {{'inset(alternatesRowBackgrounds:)' is unavailable: Use .tableStyle(.inset)}}
    }
}

private struct Tabs: View {
    @State var selection = 0

    var body: some View {
        TabView {
            Text("a") // expected-error {{'buildExpression' is unavailable: A TabView holds tabs, not views}}
            Text("a").tabItem { Text("t") } // expected-error {{'tabItem' is unavailable: Write each tab as a Tab}} expected-error {{'buildExpression' is unavailable}}
        }
        TabView(selection: $selection) {
            Text("a").tabItem { Label("A", systemImage: "a") }.tag(0) // expected-error {{'tabItem' is unavailable}} expected-error {{'buildExpression' is unavailable}}
        }
        Text("a").tabItem { Text("t") } // expected-error {{'tabItem' is unavailable: Write each tab as a Tab}}
    }
}

// The old model types.
private final class Model {
    var count = 0
}

private struct Wrappers: View {
    @StateObject var owned = Model() // expected-error {{'StateObject' is unavailable: TUI watches only @Observable models}}
    @ObservedObject var watched: Model // expected-error {{'ObservedObject' is unavailable: TUI watches only @Observable models}}
    @EnvironmentObject var shared: Model // expected-error {{'EnvironmentObject' is unavailable: TUI watches only @Observable models}}

    var body: some View {
        Text("a")
    }
}

private struct Windows: Scene {
    var body: some Scene {
        WindowGroup {
            Text("a")
        }
        .defaultSize(width: 480, height: 600) // expected-error {{'defaultSize(width:height:)' is unavailable: An app fills the terminal window}}
        .defaultSize(CGSize(width: 1, height: 1)) // expected-error {{'defaultSize' is unavailable}}
        .windowResizability(.contentSize) // expected-error {{'windowResizability' is unavailable}}
        .windowStyle(.hiddenTitleBar) // expected-error {{'windowStyle' is unavailable}}
    }
}

// MARK: - iOS SwiftUI, and UIKit's names

private struct IOSNavigationBar: View {
    var body: some View {
        NavigationStack {
            VStack {
                Text("a").navigationBarTitleDisplayMode(.large) // expected-error {{'navigationBarTitleDisplayMode' is unavailable: A title is one line of text}}
                Text("a").toolbarTitleDisplayMode(.inlineLarge) // expected-error {{'toolbarTitleDisplayMode' is unavailable: A title is one line of text, so it has no display modes. Delete this.}}
                Text("a").toolbarColorScheme(.dark) // expected-error {{'toolbarColorScheme(_:for:)' is unavailable: A bar is drawn in the app's palette, not a colour scheme of its own, so delete this. To colour a bar, use .toolbarBackground(_:for:).}}
                Text("a").toolbarVisibility(.hidden, for: .navigationBar) // expected-error {{'navigationBar' is unavailable: A pushed screen's bar belongs to its NavigationStack, which no bar modifier reaches. For the window's top bar, which shows the title, use .windowToolbar.}}
                Text("a").toolbarBackground(.blue, for: .navigationBar) // expected-error {{'navigationBar' is unavailable: A pushed screen's bar}}
                Text("a").navigationBarItems(leading: Text("l"), trailing: Text("t")) // expected-error {{'navigationBarItems(leading:trailing:)' is unavailable: Use .toolbar, with ToolbarItem(placement: .topBarLeading) and ToolbarItem(placement: .topBarTrailing).}}
                Text("a").navigationBarItems(leading: Text("l")) // expected-error {{'navigationBarItems(leading:)' is unavailable: Use .toolbar, with ToolbarItem(placement: .topBarLeading).}}
                Text("a").navigationBarItems(trailing: Button("Add") {}) // expected-error {{'navigationBarItems(trailing:)' is unavailable: Use .toolbar, with ToolbarItem(placement: .topBarTrailing).}}
                NavigationLink("x", value: 1).isDetailLink(false) // expected-error {{'isDetailLink' is unavailable: A NavigationStack has no detail column for a link to open in, so delete this. For columns, use NavigationSplitView.}}
                Text("a").navigationViewStyle(StackNavigationViewStyle()) // expected-error {{'navigationViewStyle' is unavailable}} expected-error {{'StackNavigationViewStyle' is unavailable: NavigationStack is always a stack, so delete this. For columns, use NavigationSplitView.}}
            }
        }
    }
}

private struct IOSKeyboard: View {
    @State var name = ""

    var body: some View {
        VStack {
            TextField("a", text: $name).keyboardType(.numberPad) // expected-error {{'keyboardType' is unavailable: A terminal has no on-screen keyboard to choose. Use .textContentType with .integer, .decimal, .emailAddress or .URL, which, unlike this, also filters what can be typed.}}
            TextField("a", text: $name).keyboardType(.emailAddress) // expected-error {{'keyboardType' is unavailable}}
            TextField("a", text: $name).textInputAutocapitalization(.never) // expected-error {{'textInputAutocapitalization' is unavailable: A terminal has no on-screen keyboard to capitalise words as they're typed, so delete this.}}
            TextField("a", text: $name).autocapitalization(.none) // expected-error {{'autocapitalization' is unavailable: A terminal has no on-screen keyboard to capitalise}}
            TextField("a", text: $name).submitLabel(.done) // expected-error {{'submitLabel' is unavailable: A terminal has no on-screen keyboard whose Return key could show a label, so delete this. Return still runs .onSubmit.}}
            TextField("a", text: $name).submitLabel(.continue) // expected-error {{'submitLabel' is unavailable}}
            ScrollView { Text("a") }.scrollDismissesKeyboard(.interactively) // expected-error {{'scrollDismissesKeyboard' is unavailable: A terminal has no on-screen keyboard for scrolling to put away, so delete this.}}
        }
        VStack {
            Text("a").statusBarHidden() // expected-error {{'statusBarHidden' is unavailable: A terminal has no system status bar to hide, so delete this. TUI's own StatusBar() of key hints is shown only where you place it.}}
            Text("a").statusBar(hidden: true) // expected-error {{'statusBar(hidden:)' is unavailable: A terminal has no system status bar}}
            Button("a") {}.hoverEffect(.lift) // expected-error {{'hoverEffect(_:isEnabled:)' is unavailable: TUI's controls answer the pointer by themselves, so delete this. To change a view of your own under the pointer, use .onHover.}}
            Text("a").hoverEffect(.highlight, isEnabled: true) // expected-error {{'hoverEffect(_:isEnabled:)' is unavailable}}
            Text("a").hoverEffect() // expected-error {{'hoverEffect(_:isEnabled:)' is unavailable}}
        }
    }
}

private struct IOSPresentation: View {
    @Environment(\.presentationMode) var presentationMode // expected-error {{'presentationMode' is unavailable: Use @Environment(}}
    @State var on = false
    @State var row: Row?
    @State var choice = 0
    @State var date = Date()

    var body: some View {
        VStack {
            Text("a").alert(isPresented: $on) { Alert(title: Text("t"), message: Text("m"), dismissButton: .default(Text("OK"))) } // expected-error {{'alert(isPresented:content:)' is unavailable: Use .alert(_:isPresented:actions:message:), with a Button for each action.}} expected-error {{'Alert' is unavailable: Use .alert(_:isPresented:actions:message:)}}
            Text("a").alert(item: $row) { _ in Alert(title: Text("t"), primaryButton: .destructive(Text("Delete")) {}, secondaryButton: .cancel()) } // expected-error {{'alert(item:content:)' is unavailable: Use .alert(_:isPresented:presenting:actions:message:)}} expected-error {{'Alert' is unavailable}}
            Text("a").actionSheet(isPresented: $on) { ActionSheet(title: Text("t"), buttons: [.default(Text("A")), .cancel()]) } // expected-error {{'actionSheet(isPresented:content:)' is unavailable: Use .confirmationDialog(_:isPresented:actions:), with a Button for each choice.}} expected-error {{'ActionSheet' is unavailable: Use .confirmationDialog(_:isPresented:actions:)}}
            Text("a").actionSheet(item: $row) { _ in ActionSheet(title: Text("t")) } // expected-error {{'actionSheet(item:content:)' is unavailable: Use .confirmationDialog(_:isPresented:presenting:actions:)}} expected-error {{'ActionSheet' is unavailable}}
        }
        VStack {
            Picker("a", selection: $choice) { Text("0").tag(0) }.pickerStyle(.wheel) // expected-error {{'wheel' is unavailable: A terminal can't draw a spinning wheel. Use .inline, which lists every option at once, or .menu, which opens them in a drop-down.}}
            Picker("a", selection: $choice) { Text("0").tag(0) }.pickerStyle(WheelPickerStyle()) // expected-error {{'WheelPickerStyle' is unavailable: A terminal can't draw a spinning wheel}}
            DatePicker("a", selection: $date).datePickerStyle(.wheel) // expected-error {{'wheel' is unavailable: A terminal can't draw spinning wheels. Use .field, where Up and Down step each part of the date as a wheel would.}}
            DatePicker("a", selection: $date).datePickerStyle(WheelDatePickerStyle()) // expected-error {{'WheelDatePickerStyle' is unavailable: A terminal can't draw spinning wheels}}
        }
    }
}

private func dismissing(_ mode: Binding<PresentationMode>) { // expected-error {{'PresentationMode' is unavailable: Use @Environment(}}
    mode.wrappedValue.dismiss()
}

// UIKit's names: each reaches its message, whatever member is asked of it.
@MainActor private func uiKit(url: URL) {
    _ = UIColor.red // expected-error {{'UIColor' is unavailable: TUI has no UIKit. Use a Color: .primary, .secondary, .accentColor and the roles in Color.palette follow the app's palette, as UIKit's system colours follow the system's.}}
    _ = UIColor.systemBackground.withAlphaComponent(0.5) // expected-error {{'UIColor' is unavailable: TUI has no UIKit}}
    _ = UIColor.someColourNoOneDeclared // expected-error {{'UIColor' is unavailable}}
    _ = UIColor(red: 1, green: 0.5, blue: 0, alpha: 1) // expected-error {{'UIColor' is unavailable}}
    _ = Color(uiColor: .systemBackground) // expected-error {{'init(uiColor:)' is unavailable: TUI has no UIKit. Use a Color itself: .primary, .secondary, .accentColor and the roles in Color.palette follow the app's palette.}}
    _ = Color(uiColor: UIColor.label) // expected-error {{'init(uiColor:)' is unavailable}} expected-error {{'UIColor' is unavailable}}
    _ = Color(.secondarySystemBackground) // expected-error {{'init(_:)' is unavailable: TUI has no UIKit}}
    _ = Image(uiImage: UIImage(named: "photo")!) // expected-error {{'init(uiImage:)' is unavailable: TUI has no UIKit. Show a picture with Image(.file(path)), Image(.url(url)) or Image(name, bundle:).}} expected-error {{'UIImage' is unavailable: TUI has no UIKit. Show a picture}}
    _ = UIImage(systemName: "star") // expected-error {{'UIImage' is unavailable}}
    _ = ImageRenderer(content: Text("a")).uiImage // expected-error {{'ImageRenderer' is unavailable: A view renders to cells, not to an image. Use renderOnceToString { … }, which returns the view as text, with its colours if you ask for .escapeSequences.}}
    UIApplication.shared.open(url) // expected-error {{'UIApplication' is unavailable: TUI has no UIKit. To open a URL, use @Environment(}}
    _ = UIApplication.openSettingsURLString // expected-error {{'UIApplication' is unavailable}}
    UIApplication.shared.sendAction(#selector(NSObject.copy), to: nil, from: nil, for: nil) // expected-error {{'UIApplication' is unavailable}}
    _ = UIScreen.main.bounds.width / 2 // expected-error {{'UIScreen' is unavailable: A terminal app can't see the screen, only the space it's given. To size a view to that space, use GeometryReader or .containerRelativeFrame.}}
    _ = Text("a").frame(width: UIScreen.main.bounds.width) // expected-error {{'UIScreen' is unavailable}}
    _ = UIDevice.current.userInterfaceIdiom == .pad // expected-error {{'UIDevice' is unavailable: A terminal says nothing of the device it runs on. To fit a layout to the space it's given, read @Environment(}}
    _ = UIDevice.current.name // expected-error {{'UIDevice' is unavailable}}
    UIImpactFeedbackGenerator(style: .medium).impactOccurred() // expected-error {{'UIImpactFeedbackGenerator' is unavailable: A terminal can't make feedback felt. To get attention, use .sensoryFeedback(.error, trigger:) or @Environment(}}
    UINotificationFeedbackGenerator().notificationOccurred(.success) // expected-error {{'UINotificationFeedbackGenerator' is unavailable: A terminal can't make feedback felt}}
    UISelectionFeedbackGenerator().selectionChanged() // expected-error {{'UISelectionFeedbackGenerator' is unavailable: A terminal can't make feedback felt}}
}

// A representable's conformance also reports the `body` it doesn't have: see the
// protocols' comment in UIKit+SwiftUIUnavailable.swift. The warning each expects
// is Swift 6.2's, the compiler CI runs this file with; 6.4 no longer gives it, so
// under 6.4.3 that warning is reported missing on these two lines, and nothing else.
private struct WebView: UIViewRepresentable { // expected-error {{'UIViewRepresentable' is unavailable: TUI draws in a terminal, so it can't show a UIKit view. Write a View instead, or draw with a Canvas.}} expected-error {{does not conform to protocol 'View'}} expected-note {{add stubs for conformance}} expected-warning {{unavailable class 'UIView' was used to satisfy a requirement of protocol 'UIViewRepresentable'}}
    func makeUIView(context: Context) -> UIView { UIView() } // expected-error 2 {{'UIView' is unavailable: TUI draws in a terminal}}
    func updateUIView(_ uiView: UIView, context: Context) {} // expected-error {{'UIView' is unavailable}}
}

private struct PhotoPicker: UIViewControllerRepresentable { // expected-error {{'UIViewControllerRepresentable' is unavailable: TUI draws in a terminal, so it can't show a UIKit view controller. Write a View instead, or draw with a Canvas.}} expected-error {{does not conform to protocol 'View'}} expected-note {{add stubs for conformance}} expected-warning {{unavailable class 'UIViewController' was used to satisfy a requirement of protocol 'UIViewControllerRepresentable'}}
    func makeUIViewController(context: Context) -> UIViewController { UIViewController() } // expected-error 2 {{'UIViewController' is unavailable}}
    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {} // expected-error {{'UIViewController' is unavailable}}
}

private final class AppDelegate: NSObject, UIApplicationDelegate { // expected-error {{'UIApplicationDelegate' is unavailable: A TUI app has no app delegate. Do your set-up in the App's init or a .task, and read @Environment(}}
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool { true } // expected-error 2 {{'UIApplication' is unavailable}}
}

private struct DelegateHolder {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate // expected-error {{'UIApplicationDelegateAdaptor' is unavailable: A TUI app has no app delegate.}}
}

// swiftlint:enable line_length private_swiftui_state
