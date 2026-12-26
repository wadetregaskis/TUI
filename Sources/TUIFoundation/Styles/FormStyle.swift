//  🖥️ TUI — A Terminal UI framework for Swift
//  FormStyle.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - FormStyle

/// The appearance and layout of a ``Form``.
///
/// Set it with the ``View/formStyle(_:)`` modifier:
///
/// ```swift
/// Form {
///     LabeledContent("Name") { TextField("", text: $name) }
///     Toggle("Notifications", isOn: $notify)
/// }
/// .formStyle(.grouped)
/// ```
///
/// ## Built-in styles
///
/// | Style | Description |
/// |-------|-------------|
/// | ``automatic`` | Platform default — **columns** in TUI, the classic macOS form. |
/// | ``columns`` | Labels right-aligned to a shared pillar, controls left-aligned after it. |
/// | ``grouped`` | Each ``Section`` drawn as a bordered group with its title. |
///
/// ## Custom styles
///
/// Conform to `FormStyle` and implement ``makeBody(configuration:)``, laying out
/// `configuration.content` however you like.
///
/// ## Performance
///
/// Every built-in form style conforms to `Equatable` so TUI can skip redundant
/// redraws for subtrees under ``TUI/View/formStyle(_:)``. Custom styles are
/// encouraged to conform as well; see <doc:KeepingYourAppFast>.
@preconcurrency @MainActor
public protocol FormStyle {
    /// A view representing the form's body.
    associatedtype Body: View = EmptyView

    /// Draws one form in this style.
    ///
    /// - Parameter configuration: The form's content.
    @MainActor @ViewBuilder
    func makeBody(configuration: Configuration) -> Body

    /// The properties of a form.
    typealias Configuration = FormStyleConfiguration
}

/// The properties of a form, passed to a ``FormStyle``.
///
/// You don't create this — TUI builds one per ``Form`` and hands it to the
/// active style's ``FormStyle/makeBody(configuration:)``. Mirrors SwiftUI's
/// `FormStyleConfiguration`.
public struct FormStyleConfiguration {
    /// The form's content, type-erased.
    public typealias Content = AnyView

    /// The rows and sections the form holds, for the style to lay out.
    public let content: Content

    // `Form` is TUIForms' since module split step C6, TUITextInput's from step
    // B7 until then.
    /// The memberwise initializer, spelled out because the synthesized one is
    /// internal and `Form` (in TUIForms) makes these. Not public: SwiftUI's
    /// `FormStyleConfiguration` publishes no initializer either.
    package init(content: Content) {
        self.content = content
    }
}
