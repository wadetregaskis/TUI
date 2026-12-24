//  🖥️ TUI — A Terminal UI framework for Swift
//  ViewPreferenceOverrides.swift
//
//  TUI's own settings, level by level: what the person chose in the View
//  menu or the settings panel this run, which wins over everything until the
//  app quits and is saved for the program; what they saved for this program;
//  and what they saved for all programs; and beneath them, what the scenes
//  keep from being changed at all.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUITerminalHost
import TUIView

// MARK: - The Choices

// The owner's USET-ORDER (2026-11-10): the seven layers' order. USET-SAVE: a
// choice made this run is saved as it is made.
/// TUI's own settings for this app, level by level: what the person chose in
/// the View menu or the settings panel this run, what they saved for this
/// program, and what they saved for all programs. The one model the two are
/// drawn from, so they always agree.
///
/// **Every setting the two offer** (``UserSetting``), each with its value
/// type and where the choice is held:
///
/// | Setting | Value | Held by |
/// |---|---|---|
/// | Palette | a palette's id (`String`, `PaletteRegistry`) | the palette manager, or the app's state (``displayBindings``) |
/// | Border Style | an appearance's id (`String`, `AppearanceRegistry`) | the appearance manager, or the app's state |
/// | Control Style | a `ControlStyle`'s id (`String`) | the control style manager, or the app's state |
/// | each ``ViewPreference`` | `Bool` | this, by preference |
/// | each ``ValuePreference`` | a name or a number (``SettingValue``) | this, by preference |
///
/// **Seven layers decide each, highest first**: this run's choice; the user's `TUI_*` variable; the scene's
/// own statements; what the person saved for this program; what they saved
/// for all programs; the computer's setting; TUI's default. The variable,
/// the two saved levels and the computer's setting are resolved together at
/// the root of each frame (``applyBeneathCode(to:)``);
/// the scene's statements are applied over that root (so a scene's
/// `.reduceMotion(true)` adds the aid even under `TUI_REDUCE_MOTION=0`, and
/// its `.focusFollowsPointer(_:)` replaces the variable's, as each always
/// has); and this run's choices last, in
/// ``SceneConfiguration/applyRootOverrides(to:)``, so they reach the page,
/// the bars and every window alike. A view that writes one of the values for
/// its own subtree still decides there, as anywhere. A display option goes
/// to its manager rather than through the root (``follow(_:)``), and a scene
/// that states its own decides it outright.
///
/// A choice made this run is saved for the program as it is made, under `TUISettings.<key>` in the program's store, so the next run starts
/// from it, at the fourth layer. The settings for all programs are a file of
/// the person's (``AllProgramsSettingsFile``), read at launch and when the
/// terminal regains the focus. A loop given no store keeps nothing: a test's,
/// unless it gives one. Each app has its own, reached through the environment
/// (``EnvironmentValues/viewPreferenceOverrides``).
///
/// **A setting the app excludes** (`Scene.builtInSettings(excluding:)`) has
/// none of the person's three layers: not this run's, not this program's, not
/// all programs'. What they saved is kept, unread, for the day it isn't
/// excluded, and for their other programs.
@MainActor
package final class ViewPreferenceOverrides {
    /// The choices made this run, by setting.
    private var run = SettingsLayer()

    /// What the person saved for this program, as read when the store was
    /// adopted and changed since.
    package private(set) var program = SettingsLayer()

    /// What the person saved for all programs, as last read from their file.
    package private(set) var allPrograms = SettingsLayer()

    /// Where this program's settings are kept: the store an `@AppStorage` that
    /// names none uses, in a running app; `nil` keeps nothing.
    private var programStore: (any StorageBackend)?

    /// The person's file of settings for all programs; `nil` reads and
    /// writes none.
    private var allProgramsFile: AllProgramsSettingsFile?

    /// The app's managers of the display options, which a choice of one goes
    /// to.
    private let managers: [DisplayOption: ThemeManager]

    /// Asks for the frame that draws a new choice.
    private let renderTrigger: () -> Void

    /// The app's own state for the display options, where the scene's
    /// commands hand some to `DisplayCommands`: what a choice of the settings
    /// panel's View tab goes to, as the View menu's does. Posted by the menu
    /// bar as it collects the commands, after the content has drawn, so the
    /// panel goes by the last frame's — the same bindings, frame after frame.
    package var displayBindings = DisplayChoices.Bindings()

    /// What the user's `TUI_*` variables state for this launch, by setting:
    /// the second layer.
    var variables = SettingsLayer() {
        didSet { if variables != oldValue { invalidate() } }
    }

    /// The host's own settings, where the user is at this machine: the
    /// computer's, the sixth layer.
    var host = HostSettings() {
        didSet { if host != oldValue { invalidate() } }
    }

    /// The settings the app's scenes exclude, from the last frame's scenes
    /// (``setExcluded(_:)``).
    package private(set) var excluded: Set<UserSetting> = []

    /// How many times what the settings come to may have changed: compared
    /// frame to frame, to draw again what a memo kept
    /// (``EnvironmentSnapshot``).
    package private(set) var generation = 0

    /// What each layer comes to, until something changes it: a frame writes
    /// these and looks nothing up.
    private var resolved: Resolved?

    /// Choices for an app whose display options `managers` hold and whose
    /// frames `renderTrigger` asks for, keeping nothing until it adopts a
    /// store (``adopt(programStore:allProgramsFile:)``).
    package init(managers: [DisplayOption: ThemeManager] = [:], renderTrigger: @escaping () -> Void = {}) {
        self.managers = managers
        self.renderTrigger = renderTrigger
    }

    /// Keeps this program's settings in `programStore` and reads the person's
    /// for all programs from `allProgramsFile`, starting from what each holds:
    /// the display managers move to the options saved. A value the store holds
    /// that no setting can take is left out.
    package func adopt(programStore: (any StorageBackend)?, allProgramsFile: AllProgramsSettingsFile?) {
        invalidate()
        self.programStore = programStore
        self.allProgramsFile = allProgramsFile
        program = SettingsLayer()
        if let programStore {
            for setting in UserSetting.allCases {
                let value = Self.read(setting, from: programStore)
                if let value, setting.accepts(value) { program[setting] = value }
            }
        }
        allPrograms = allProgramsFile?.read() ?? SettingsLayer()
        DisplayOption.allCases.forEach(follow)
        renderTrigger()
    }

    /// What `store` holds for `setting`, in the kind of value it takes.
    private static func read(_ setting: UserSetting, from store: any StorageBackend) -> SettingValue? {
        let key = setting.programStoreKey
        return switch setting.defaultValue {
        case .bool: store.entry(forKey: key, as: Bool.self).value.map(SettingValue.bool)
        case .identifier: store.entry(forKey: key, as: String.self).value.map(SettingValue.identifier)
        case .number: store.entry(forKey: key, as: Double.self).value.map(SettingValue.number)
        }
    }

    /// Reads the person's file of settings for all programs again, where it
    /// may have changed: another program writes it too. A change draws a frame,
    /// and moves the managers of the display options it is a change to. The
    /// others stay where they are: a palette chosen with its key is saved
    /// nowhere, and any change at all took it back to the default.
    package func reloadAllPrograms() {
        guard let allProgramsFile else { return }
        let read = allProgramsFile.read()
        guard read != allPrograms else { return }
        let before = allPrograms
        allPrograms = read
        invalidate()
        for option in DisplayOption.allCases where read.identifier(option) != before.identifier(option) { follow(option) }
        renderTrigger()
    }

    // MARK: What the App Excludes

    /// Notes the settings the app's scenes exclude: each frame, from its
    /// scenes. A display option newly excluded goes back to TUI's default, and
    /// one no longer excluded to what the person chose.
    ///
    /// - Returns: Whether that changed, so what was drawn from these settings
    ///   before is to be drawn again.
    func setExcluded(_ settings: Set<UserSetting>) -> Bool {
        guard settings != excluded else { return false }
        let changed = settings.symmetricDifference(excluded)
        excluded = settings
        invalidate()
        for option in DisplayOption.allCases where changed.contains(.display(option)) { follow(option) }
        return true
    }

    /// Those of `settings` the app does not exclude, in order: what the panel
    /// and the View menu offer.
    package func offered(_ settings: [UserSetting]) -> [UserSetting] {
        excluded.isEmpty ? settings : settings.filter { !excluded.contains($0) }
    }

    // MARK: This Run, and This Program

    /// The choice made this run for `preference`, or `nil` for none. Setting
    /// one chooses it (``choose(_:_:)``); setting `nil` gives it back
    /// (``giveBack(_:)``).
    package subscript(preference: ViewPreference) -> Bool? {
        get { run.isOn(preference) }
        set {
            if let newValue {
                choose(.preference(preference), .bool(newValue))
            } else {
                giveBack(.preference(preference))
            }
        }
    }

    /// Chooses `value` for `setting` this run, and saves it for this program:
    /// what the View menu and the settings panel do. A display option goes to
    /// its manager. Nothing for one the app excludes.
    package func choose(_ setting: UserSetting, _ value: SettingValue) {
        guard setting.accepts(value), !excluded.contains(setting) else { return }
        let key = setting.programStoreKey
        switch value {
        case .bool(let isOn): programStore?.setValue(isOn, forKey: key)
        case .identifier(let id): programStore?.setValue(id, forKey: key)
        case .number(let number): programStore?.setValue(number, forKey: key)
        }
        run[setting] = value
        program[setting] = value
        changed(setting)
    }

    /// Whether this program sets `setting`: the person chose it this run, or
    /// saved it for the program in an earlier one. What the settings panel's
    /// "set here" box shows for this program.
    package func isSetForProgram(_ setting: UserSetting) -> Bool {
        run[setting] != nil || program[setting] != nil
    }

    /// Gives `setting` back for this program: forgets this run's choice and
    /// what was saved for the program, so the program's code, the variable,
    /// the settings for all programs or the computer's setting decide it again.
    package func giveBack(_ setting: UserSetting) {
        run[setting] = nil
        program[setting] = nil
        programStore?.removeValue(forKey: setting.programStoreKey)
        changed(setting)
    }

    // MARK: All Programs

    /// Sets `setting` to `value` in the person's settings for all programs,
    /// or gives it back there where `value` is `nil`: shown at once wherever
    /// this run and this program leave the setting to them.
    package func setForAllPrograms(_ setting: UserSetting, _ value: SettingValue?) {
        if let value, !setting.accepts(value) { return }
        allPrograms[setting] = value
        allProgramsFile?.write(value, for: setting)
        changed(setting)
    }

    // MARK: Resolving

    /// What the person chose for `setting`, this run or saved for this program
    /// or for all: `nil` where they said nothing, or the app excludes it.
    package func saved(_ setting: UserSetting) -> SettingValue? {
        excluded.contains(setting) ? nil : run[setting] ?? program[setting] ?? allPrograms[setting]
    }

    /// What each layer comes to for every setting but the display options.
    private struct Resolved {
        /// What the layers beneath the scene's own statements come to, for
        /// each setting one of them states.
        var beneathCode: [(setting: UserSetting, value: SettingValue)] = []
        /// This run's choices, over the scene's.
        var overCode: [(setting: UserSetting, value: SettingValue)] = []
        /// Whether the computer's "does not blink" stills the text cursor: not
        /// where the person chose an animation in these settings.
        var stillsTextCursor = false
    }

    /// Forgets what the layers came to.
    private func invalidate() {
        resolved = nil
        generation &+= 1
    }

    /// Draws `setting` as it now is.
    private func changed(_ setting: UserSetting) {
        invalidate()
        if case .display(let option) = setting { follow(option) }
        renderTrigger()
    }

    /// The layers, resolved: from the last time, unless something changed.
    private var layers: Resolved {
        if let resolved { return resolved }
        var layers = Resolved()
        for setting in UserSetting.allCases {
            if case .display = setting { continue }
            if let value = valueBeneathCode(setting) { layers.beneathCode.append((setting, value)) }
            if let value = run[setting], !excluded.contains(setting) { layers.overCode.append((setting, value)) }
        }
        let animation = UserSetting.value(.textCursorAnimation)
        layers.stillsTextCursor =
            host.inputTimings.textCursorBlinks == false
            && saved(animation) == nil
        resolved = layers
        return layers
    }

    /// What decides `setting` beneath the scene's own statements: the user's
    /// variable for this launch; else what the person saved for this program;
    /// else for all programs; else the computer's setting. `nil` where none of
    /// them says, which leaves TUI's default. Not the person's two for a
    /// setting the app excludes.
    private func valueBeneathCode(_ setting: UserSetting) -> SettingValue? {
        variables[setting] ?? saved(setting) ?? system(setting)
    }

    /// What `setting` inherits where the person's settings for all programs
    /// leave it unset: the computer's setting, else TUI's default. What the
    /// settings panel shows, faint, for a setting they don't set.
    package func inheritedBeneathAllPrograms(_ setting: UserSetting) -> SettingValue {
        system(setting) ?? setting.defaultValue
    }

    /// The computer's setting for `setting`, where it has one: an
    /// accessibility preference only where it is on.
    private func system(_ setting: UserSetting) -> SettingValue? {
        switch setting {
        case .preference(let preference):
            preference.accessibility.flatMap { host.accessibility.contains($0) ? .bool(true) : nil }
        case .value(.springLoadingDelay): host.springLoadingDelay.map(SettingValue.seconds)
        case .value(.doubleClickInterval): host.inputTimings.doubleClickInterval.map(SettingValue.seconds)
        case .value(.textCursorSpeed):
            host.inputTimings.textCursorBlinkHalf.flatMap {
                $0 > .zero ? .number(CursorTimer.standardBlinkHalf / $0) : nil
            }
        default: nil
        }
    }

    /// Moves `option`'s manager to the option the layers choose: this run's,
    /// else this program's, else all programs', else TUI's default. A scene
    /// that states its own is drawn with it all the same.
    private func follow(_ option: DisplayOption) {
        guard let manager = managers[option] else { return }
        let chosen = saved(.display(option)) ?? .identifier(option.defaultIdentifier)
        guard case .identifier(let id) = chosen, manager.current.id != id, let item = manager.items.first(where: { $0.id == id }) else { return }
        manager.setCurrent(item)
    }

    /// Writes what the layers beneath the scene's own statements come to into
    /// `environment`, at the root of a frame: only what one of them states, so
    /// a person who has chosen nothing costs the frame nothing.
    func applyBeneathCode(to environment: inout EnvironmentValues) {
        let layers = layers
        for (setting, value) in layers.beneathCode { setting.set(value, in: &environment) }
        if layers.stillsTextCursor { environment.textCursorBlinks = false }
    }

    /// Writes every choice made this run into `environment`, over what was
    /// there.
    package func apply(to environment: inout EnvironmentValues) {
        for (setting, value) in layers.overCode { setting.set(value, in: &environment) }
    }
}

// MARK: - Environment

/// Environment key for the app's View menu choices.
private struct ViewPreferenceOverridesKey: EnvironmentKey {
    static var defaultValue: ViewPreferenceOverrides? { nil }
}

extension EnvironmentValues {
    /// What the person chose in the View menu for this run, or `nil` outside
    /// a running app. The render loop writes it at the root of every frame,
    /// through ``ViewPreferenceOverrides/publish(into:)``.
    package var viewPreferenceOverrides: ViewPreferenceOverrides? {
        get { self[ViewPreferenceOverridesKey.self] }
        set { self[ViewPreferenceOverridesKey.self] = newValue }
    }
}

extension ViewPreferenceOverrides {
    /// Puts these choices in `environment`, and says there whether the views
    /// keep what the reader set in them (``EnvironmentValues/keepsViewState``):
    /// where the app keeps its settings — a running app in its store, a
    /// `TestApp` in memory — its views keep their state beside them, so the
    /// next launch puts a split view's dividers back. A bare render keeps
    /// nothing.
    package func publish(into environment: inout EnvironmentValues) {
        environment.viewPreferenceOverrides = self
        environment.keepsViewState = programStore != nil
    }
}
