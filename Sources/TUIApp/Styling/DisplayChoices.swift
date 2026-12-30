//  🖥️ TUI — A Terminal UI framework for Swift
//  DisplayChoices.swift
//
//  The display options a person chooses among — the palette, the border
//  style and the control style — as `Picker`s with the one in force
//  selected: what the View menu's submenus and the settings panel's View
//  tab are made of.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIChrome
import TUIFoundation
import TUIPickers

// MARK: - Display Choices

/// The palette, border style and control style choices, each a `Picker` of the
/// built-in options with the one in force selected: View ▸ Palette ▸, Border
/// Style ▸ and Control Style ▸ — `DisplayCommands`', or the View menu's own
/// where the commands don't offer them — and the settings panel's View tab.
///
/// Each chooses through a binding where one is given, and otherwise through
/// the app's manager — the palette and appearance managers the `t` and `a`
/// keys cycle, and the control style manager — so a choice is drawn
/// everywhere at once. Where the window in front's scene states its own
/// option (`.palette(_:)`, `.appearance(_:)`, an `.environment` of one of
/// them), a manager's choice would show nothing: that picker is disabled,
/// showing the scene's choice where it is a built-in one, saying why.
@MainActor
package struct DisplayChoices {
    /// The managers the choices go to where no binding is given.
    let paletteManager: ThemeManager<any Palette>?
    let appearanceManager: ThemeManager<Appearance>?
    let controlStyleManager: ThemeManager<ControlStyle>?

    /// Which of the three the window in front's scene states for itself.
    let setByScene: SceneDisplayOptions

    /// What is in force, shown selected where the scene states it.
    let paletteInForce: any Palette
    let appearanceInForce: Appearance
    let controlStyleInForce: ControlStyle

    /// TUI's own settings, which a choice through a manager goes to, saved
    /// for the program (``ViewPreferenceOverrides/choose(_:_:)``); `nil`
    /// chooses through the managers alone.
    let overrides: ViewPreferenceOverrides?

    /// The app's own state, where it holds an option itself.
    let palette: Binding<any Palette>?
    let appearance: Binding<Appearance>?
    let controlStyle: Binding<ControlStyle>?

    /// The app's own state for each of the three, where it holds one itself:
    /// what `DisplayCommands` was handed.
    package struct Bindings {
        package var palette: Binding<any Palette>?
        package var appearance: Binding<Appearance>?
        package var controlStyle: Binding<ControlStyle>?

        package init(
            palette: Binding<any Palette>? = nil, appearance: Binding<Appearance>? = nil,
            controlStyle: Binding<ControlStyle>? = nil
        ) {
            self.palette = palette
            self.appearance = appearance
            self.controlStyle = controlStyle
        }
    }

    /// The choices over `environment`'s managers and what is in force there,
    /// each going to the app's own state where its `DisplayCommands` handed
    /// some over (``ViewPreferenceOverrides/displayBindings``): what the
    /// settings panel's View tab and the View menu's own pickers show.
    package init(environment: EnvironmentValues) {
        let bound = environment.viewPreferenceOverrides?.displayBindings ?? Bindings()
        self.init(
            managers: (environment.paletteManager, environment.appearanceManager, environment.controlStyleManager),
            setByScene: environment.displayOptionsSetByScene,
            inForce: (environment.palette, environment.appearance, environment.controlStyle),
            bindings: (bound.palette, bound.appearance, bound.controlStyle),
            overrides: environment.viewPreferenceOverrides)
    }

    /// The choices over `managers` — the palette's, the appearance's and the
    /// control style's — with what is `inForce` in the same order, each going
    /// to its binding in `bindings` where one is given, and otherwise to
    /// `overrides`, which saves it for the program, where they are given.
    package init(
        managers: (ThemeManager<any Palette>?, ThemeManager<Appearance>?, ThemeManager<ControlStyle>?), setByScene: SceneDisplayOptions,
        inForce: (any Palette, Appearance, ControlStyle),
        bindings: (Binding<any Palette>?, Binding<Appearance>?, Binding<ControlStyle>?),
        overrides: ViewPreferenceOverrides? = nil
    ) {
        (paletteManager, appearanceManager, controlStyleManager) = managers
        self.overrides = overrides
        self.setByScene = setByScene
        (paletteInForce, appearanceInForce, controlStyleInForce) = inForce
        (palette, appearance, controlStyle) = bindings
    }

    /// The three pickers, in the order the View menu lists them: as a menu's
    /// submenus, where a disabled one says why in its help.
    @ViewBuilder package var pickers: some View {
        menuPicker(.palette)
        menuPicker(.borderStyle)
        menuPicker(.controlStyle)
    }

    /// `option`'s picker as the View menu lists it (``pickers``).
    package func menuPicker(_ option: DisplayOption) -> some View { picker(for: option, explainingInPlace: false) }

    /// `option`'s picker as the settings panel's View tab lists it: a disabled
    /// one says why on a line of its own under it, in place, since a disabled
    /// control takes no focus to show its help on.
    package func formRow(_ option: DisplayOption) -> some View { picker(for: option, explainingInPlace: true) }

    /// The identifier of the option `option`'s picker shows.
    package func identifierShown(_ option: DisplayOption) -> String {
        switch option {
        case .palette: paletteSelection.wrappedValue
        case .borderStyle: appearanceSelection.wrappedValue
        case .controlStyle: controlStyleSelection.wrappedValue.id
        }
    }

    /// Whether a choice of `option` goes to TUI's own settings, saved for the
    /// program: no binding takes it, the scene does not state its own, and a
    /// manager holds it.
    package func choosesThroughSettings(_ option: DisplayOption) -> Bool {
        let bound =
            switch option {
            case .palette: palette != nil
            case .borderStyle: appearance != nil
            case .controlStyle: controlStyle != nil
            }
        return !bound && overrides != nil && availability(option.sceneOption) == .available
    }

    /// `option`'s picker; a disabled one's reason on a line of its own under
    /// it where `explainingInPlace`, or in its help.
    @ViewBuilder
    private func picker(for option: DisplayOption, explainingInPlace: Bool) -> some View {
        let availability = availability(option.sceneOption)
        let focusID = "tui.settings.\(UserSetting.display(option).key)"
        switch option {
        case .palette:
            picker(.palette, selection: paletteSelection, availability: availability, explainingInPlace, focusID: focusID) {
                ForEach(0..<PaletteRegistry.all.count, id: \.self) { index in
                    Text(verbatim: PaletteRegistry.all[index].name).tag(PaletteRegistry.all[index].id)
                }
            }
        case .borderStyle:
            picker(.borderStyle, selection: appearanceSelection, availability: availability, explainingInPlace, focusID: focusID) {
                ForEach(0..<AppearanceRegistry.all.count, id: \.self) { index in
                    Text(verbatim: AppearanceRegistry.all[index].localizedName).tag(AppearanceRegistry.all[index].id)
                }
            }
        case .controlStyle:
            picker(.controlStyle, selection: controlStyleSelection, availability: availability, explainingInPlace, focusID: focusID) {
                ForEach(0..<ControlStyle.standardStyles.count, id: \.self) { index in
                    Text(verbatim: ControlStyle.standardStyles[index].name).tag(ControlStyle.standardStyles[index])
                }
            }
        }
    }
}

// MARK: - The Pickers

extension DisplayChoices {
    /// Whether a choice of `option` would show, and if not, whether the scene
    /// is why.
    private enum Availability {
        /// Through the binding, or the manager.
        case available
        /// The scene states its own, which a manager's choice would not show
        /// through.
        case setByScene
        /// No binding and no manager: outside a running app.
        case unavailable
    }

    /// Whether a choice of `option` shows: always through a binding, and
    /// through the manager unless the scene states its own.
    private func availability(_ option: SceneDisplayOptions) -> Availability {
        let (bound, managed): (Bool, Bool) =
            switch option {
            case .palette: (palette != nil, paletteManager != nil)
            case .appearance: (appearance != nil, appearanceManager != nil)
            default: (controlStyle != nil, controlStyleManager != nil)
            }
        if bound { return .available }
        if setByScene.contains(option) { return .setByScene }
        return managed ? .available : .unavailable
    }

    /// Whether one of the menu's pickers (``menuPicker(_:)``) is disabled for the
    /// scene's sake, and says so in its help.
    package var saysWhyInHelp: Bool {
        DisplayOption.allCases.contains { availability($0.sceneOption) == .setByScene }
    }

    /// A `Picker` over `options`, titled `title`: in a menu, a submenu with
    /// the selected option checked. Where a choice would not show it is
    /// disabled — in a menu, a submenu of disabled items, which still opens,
    /// as macOS draws a disabled picker — saying so where the scene is why:
    /// in its help, or `explainingInPlace`, on a secondary line under it.
    @ViewBuilder
    private func picker<Selection: Hashable, Options: View>(
        _ title: LocalizationKey.Menu, selection: Binding<Selection>, availability: Availability,
        _ explainingInPlace: Bool, focusID: String, @ViewBuilder options: () -> Options
    ) -> some View {
        let service = LocalizationService.shared
        let picker = Picker(service.string(for: title), selection: selection, content: options).focusID(focusID)
        let reason = service.string(for: LocalizationKey.Menu.displaySetByApp)
        switch availability {
        case .available:
            picker
        case .setByScene where explainingInPlace:
            picker.disabled(true)
            Text(verbatim: reason).foregroundStyle(.secondary)
        case .setByScene:
            picker
                .disabled(true)
                .help(Text(verbatim: reason))
        case .unavailable:
            picker.disabled(true)
        }
    }

    /// The palette chosen, by its id: the binding's, or the manager's — or,
    /// where the scene states its own, that one's, which is what is drawn.
    private var paletteSelection: Binding<String> {
        if let palette {
            return Binding(
                get: { palette.wrappedValue.id },
                set: { id in PaletteRegistry.palette(withId: id).map { palette.wrappedValue = $0 } })
        }
        let manager = paletteManager
        let stated = setByScene.contains(.palette) ? paletteInForce.id : nil
        let choose = chooser(.palette) { id in PaletteRegistry.palette(withId: id).map { manager?.setCurrent($0) } }
        return Binding(get: { stated ?? manager?.current.id ?? "" }, set: choose)
    }

    /// The border appearance chosen, by its id, as ``paletteSelection``.
    private var appearanceSelection: Binding<String> {
        if let appearance {
            return Binding(
                get: { appearance.wrappedValue.id },
                set: { id in
                    AppearanceRegistry.all.first { $0.id == id }.map { appearance.wrappedValue = $0 }
                })
        }
        let manager = appearanceManager
        let stated = setByScene.contains(.appearance) ? appearanceInForce.id : nil
        let choose = chooser(.borderStyle) { id in
            AppearanceRegistry.all.first { $0.id == id }.map { manager?.setCurrent($0) }
        }
        return Binding(get: { stated ?? manager?.current.id ?? "" }, set: choose)
    }

    /// The control style chosen, as ``paletteSelection``.
    private var controlStyleSelection: Binding<ControlStyle> {
        if let controlStyle { return controlStyle }
        let manager = controlStyleManager
        let stated = setByScene.contains(.controlStyle) ? controlStyleInForce : nil
        let choose = chooser(.controlStyle) { id in
            ControlStyle.standardStyles.first { $0.id == id }.map { manager?.setCurrent($0) }
        }
        return Binding(get: { stated ?? manager?.current ?? .automatic }, set: { choose($0.id) })
    }

    /// What choosing `option` by its identifier does where no binding takes
    /// it: TUI's own settings choose it, saved for the program, or else
    /// `manager` does, for the run.
    private func chooser(
        _ option: DisplayOption, manager: @escaping (String) -> Void
    ) -> (String) -> Void {
        guard let overrides, !overrides.excluded.contains(.display(option)) else { return manager }
        return { id in overrides.choose(.display(option), .identifier(id)) }
    }
}
