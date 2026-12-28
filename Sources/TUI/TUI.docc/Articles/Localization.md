# Localization

Show your app in several languages, with TUI's own words already translated.

## Overview

TUI provides built-in support for 7 languages: English, German, French, Italian, Spanish, Simplified Chinese, and Japanese. All framework strings use a type-safe, dot-notation based localisation system with persistent language preferences and automatic fallback chains.

### Key Features

- **Type-safe keys**: Compile-time verified `LocalizationKey` enums with IDE autocomplete
- **7 languages built-in**: EN, DE, FR, IT, ES, ZH, JA with complete translations
- **Persistent storage**: Language preference saved and restored per-app, in the platform config directory (macOS Application Support, Linux XDG config, Windows `%APPDATA%`)
- **Fallback chain**: Current language → English → key itself for graceful degradation
- **Thread-safe**: Safe language switching from any thread at runtime
- **Yours to extend**: Register your own translations, or use a `Localizable.strings` file

## Quick Start

### Display Localised Strings

Use `LocalizedString` to show localised text:

```swift
import TUI

VStack {
    LocalizedString(LocalizationKey.Button.ok)
    LocalizedString(LocalizationKey.Error.notFound)
    LocalizedString(LocalizationKey.Dialog.confirm)
}
```

Or use the `Text(localized:)` convenience initialiser:

```swift
Text(localized: LocalizationKey.Button.save)
```

### A String Literal Is Already a Key

A *key* is a name for a piece of text, such as `button.save`, that is looked up
in the translations for the language the app is running in: ones you register
in code, or a `Localizable.strings` file in that language's `.lproj` folder,
such as `de.lproj` (see <doc:Localization#Language-Switching>).

Every control that takes a title also takes a ``LocalizedStringKey``, and a
string **literal** binds there — so the plainest spelling is already localized:

```swift
Text("button.save")       // looked up
Text(fileName)            // NOT looked up — a computed String is content
Text(verbatim: "literal") // opted out explicitly
```

This is SwiftUI's rule, and nothing about it is magic: ``Text`` has one
initialiser taking a `LocalizedStringKey` and another generic over
`StringProtocol`, and the generic one is marked `@_disfavoredOverload` (an attribute that tells
Swift to choose the other one when both fit) so a literal picks the key. A `String` you computed cannot become a key, so a file
path or a person's name is never looked up by accident.

Nothing breaks if a key is missing. Lookup falls back to English and then to
the key itself, so an app that registers no translations displays exactly the
literals it wrote.

#### It is not only `Text`

The same pair exists wherever a control takes display text, which is what makes
the rule worth knowing rather than a `Text` curiosity:

```swift
Button("button.save") { save() }
Toggle("settings.notifications", isOn: $on)
TextField("field.name", text: $name)
Section("section.advanced") { … }
Label("menu.favourites", systemImage: "star")
List("list.inbox", selection: $id) { … }
Table(files, selection: $id) { TableColumn("column.size", value: \.size) }
```

…and on the modifiers that carry text: ``TUI/View/navigationTitle(_:)-(LocalizedStringKey)``,
``TUI/View/alert(_:isPresented:actions:)-(LocalizedStringKey,_,_)``,
``TUI/View/confirmationDialog(_:isPresented:titleVisibility:actions:)-(LocalizedStringKey,_,_,_)``,
`searchable(prompt:)`, `badge(_:)` and `listEmptyPlaceholder(_:)`.

The TUI-specific chrome follows the same rule — a terminal app's dialogs, cards
and status bar are display text like any other:

```swift
Dialog(title: "dialog.settings") { … }
AlertPanel(title: "alert.unsaved.title", message: "alert.unsaved.body")
Card(title: "card.summary") { … }
StatusBarItem(shortcut: "q", label: "status.quit") { quit() }
NotificationService.current.post("notice.saved")
```

An ``AlertPanel``'s **message** is a key too, unlike a value: it is prose the reader
has to understand. Both of its slots must be literals or neither is looked up,
since a computed `String` in either one selects the plain-`String` overload.

Only **display text** is a key. A value the control is *showing you* is not:
`LabeledContent("row.size", value: fileSize)` looks up the label and prints the
size, an SF Symbol name is a symbol name, and a `Table`'s cells come from the
data. Nor is a **glyph**: a ``StatusBarItem``'s `shortcut` — `"q"`, `"⎋"`,
`"⌃Q"` — is the key you press, the same in every language, and the item derives
its identity from it. (The one key named by a word, the space bar, is named in
the app's language by ``Shortcut/space`` itself, as macOS names it in a menu.)
If it would be wrong to translate it, it is not a key.

> Tip: You never have to use this. `Button(myLocalizedString)` — a computed
> `String` — is the disfavoured overload and is displayed exactly as given,
> which is why an app that resolves its own strings keeps working unchanged.

#### Your own controls

Nothing here is privileged: spell out the same pair and your components join in.
``LocalizedStringKey/localized`` resolves the key, and `@_disfavoredOverload`
is what makes a literal prefer the first initialiser — without it `String` wins
outright, because it is a string literal's default type.

```swift
struct FieldRow: View {
    let label: String

    init(_ labelKey: LocalizedStringKey) { self.init(labelKey.localized) }

    @_disfavoredOverload
    init(_ label: String) { self.label = label }

    var body: some View { Text(label.padded(to: 20)) }
}

FieldRow("form.email")   // looked up
FieldRow(person.name)    // shown as given
```

Resolving to a `String` — rather than storing the key and handing it to a
`Text` — is what lets the row pad, truncate or align it, which a terminal
control usually has to do. The Example app's `DemoSection` and `ValueDisplayRow`
are written exactly this way.

Interpolation builds one key for every value, with `%@` where each value went:

```swift
Text("Moved \(count) rows to \(destination)")
// key: "Moved %@ rows to %@"
```

Register that key once and every value reuses it. The key is also looked up
as SwiftUI spells it, first: an integer as `%lld` (`%d` for an `Int32` and
smaller, `%llu`/`%u` unsigned), a `Double` as `%lf`, a `Float` as `%f`, and a
`specifier:` as written, so `"Moved %lld rows to %@"` — the key a String
Catalog extracted from SwiftUI code holds — is found too. A translation may reorder
the values with `%2$@`, since word order differs between languages, and values
are converted eagerly — `\(value, format: .percent)` works.

A number interpolated with no specifier is written in the locale, as SwiftUI
writes it: `\(1234567)` is `1,234,567` in English, `1.234.567` in German. The
locale is `\.locale` — the app's, or the one a subtree sets for the `Text`s
below it. A floating-point number has at most six fraction digits and no
trailing zeros, `3.5` where SwiftUI writes `3.500000`: a deliberate deviation (see <doc:DifferencesFromSwiftUI>).
Interpolate a `String` for a number that must not be grouped, such as a year:
`Text("© \(String(year))")`. A number with a `specifier:` is written by exactly
that conversion, in the same locale: `\(price, specifier: "%.2f")` is `3.14` in
English and `3,14` in German, and its key keeps the specifier, as SwiftUI's does,
so a translation keyed `"Price %.2f"` matches. A key with **no**
interpolations is never scanned for placeholders, so `Text("100% done")` says
100% done.

### Switch Language at Runtime

An app's language is the `\.locale` at the root of its scene, as in SwiftUI:

```swift
WindowGroup { ContentView() }
    .environment(\.locale, Locale(identifier: "de"))
```

Everything the scene draws reads its words in German — a `Text` or a
`Button` made from a key, and also the words read where no view is drawing:
the status bar's and the menu bar's labels, undo titles, a title read when a
view is made. A subtree's own `.environment(\.locale, …)` still wins below it.
A locale's script and region count, as in SwiftUI: `zh-Hant` (or `zh_TW`)
reads your Traditional Chinese strings and never your Simplified ones, and
`pt_BR` reads your `pt-BR` strings, then your `pt` ones (see
<doc:Localization#Script-and-Region>). `Text(localized: "key")` follows it as
`Text("key")` does.
Words read outside the app's work (on a queue of the app's own) are in the
process's language, which `setLanguage(_:)` sets and keeps for the next run:

```swift
LocalizationService.shared.setLanguage(.german)
// UI automatically re-renders with German strings
```

### Supported Languages

- `.english` - English
- `.german` - Deutsch
- `.french` - Français
- `.italian` - Italiano
- `.spanish` - Español
- `.simplifiedChinese` - 简体中文
- `.japanese` - 日本語

## Type-Safe Keys

All localised strings are available as `LocalizationKey` enums organised by category. The lists below are examples, not the whole set; the enums grow as the framework draws more text. This provides compile-time safety, IDE autocomplete, and refactoring support.

### Key Categories

#### Button Keys

Button strings, including: ok, cancel, yes, no, save, delete, close, apply, reset, submit, search, clear, add, remove, edit, done, next, previous, back, forward, refresh, rename, copy, paste

```swift
LocalizationKey.Button.ok
LocalizationKey.Button.cancel
LocalizationKey.Button.save
```

#### Label Keys

Label strings, including: search, name, description, value, status, error, warning, info, loading, empty, none, page, item, items, total, from, to, and the labels of the framework's own controls (find and replace, sidebar and inspector toggles, toolbar customisation)

```swift
LocalizationKey.Label.name
LocalizationKey.Label.description
LocalizationKey.Label.status
```

#### Error Keys

Error strings: invalidInput, requiredField, notFound, accessDenied, networkError, unknown, invalidFormat, operationFailed, timeout, fileNotFound, permissionDenied

```swift
LocalizationKey.Error.invalidInput
LocalizationKey.Error.notFound
LocalizationKey.Error.timeout
```

#### Placeholder Keys

Placeholder strings, including: search, enterText, enterValue, selectOption, enterName, chooseFile

```swift
LocalizationKey.Placeholder.search
LocalizationKey.Placeholder.enterText
LocalizationKey.Placeholder.selectOption
```

#### Menu Keys

Menu strings, including: file, edit, view, help, new, open, save, exit, about, settings, quitApp, undo, redo, and the View menu's accessibility and display items (reduceMotion, increaseContrast, differentiateWithoutColor, palette, borderStyle, …)

```swift
LocalizationKey.Menu.file
LocalizationKey.Menu.edit
LocalizationKey.Menu.help
```

#### Dialog Keys

Dialog strings, including: confirm, deleteConfirmation, unsavedChanges, overwriteConfirmation, exitConfirmation, success, error, and the quit confirmation's title, message and buttons

```swift
LocalizationKey.Dialog.confirm
LocalizationKey.Dialog.deleteConfirmation
LocalizationKey.Dialog.unsavedChanges
```

#### Validation Keys

Validation strings: emailInvalid, passwordTooShort, usernameTaken, fieldRequired

```swift
LocalizationKey.Validation.emailInvalid
LocalizationKey.Validation.passwordTooShort
LocalizationKey.Validation.usernameTaken
```

#### Status Bar Keys

Status bar strings, including the built-in system items (quit, appearance, theme, undo, redo) and the labels the framework's controls put in the bar (dismiss, cancel, select, toggle, copied, …)

```swift
LocalizationKey.StatusBar.quit
LocalizationKey.StatusBar.appearance
LocalizationKey.StatusBar.theme
```

#### Words of TUI's Own Controls

Some words TUI's controls draw have no public key: an image's line when it can't load, the colour picker's and the
gradient editor's titles and tabs, the scroll indicators' "N more rows below", and an Undo or Redo title with its
step's name ("Löschen widerrufen", joined as macOS joins it in each language). They're translated in all seven
languages, follow a subtree's `\.locale` as a control's other words do, and change as any of TUI's words change:
register a translation of the key, or put it in your `TUI.strings`.

A phrase with a count in it has a form for each plural category, `.one` and `.other`, and the count picks the one
its language uses: "1 weitere Zeile unten" in German, "0 ligne de plus au-dessus" in French, where zero is singular.

## Using Localised Strings

### LocalizedString View

Display a localised string as a View component:

```swift
struct MyView: View {
    var body: some View {
        VStack {
            LocalizedString(LocalizationKey.Button.save)
            LocalizedString(LocalizationKey.Error.invalidInput)
            LocalizedString(LocalizationKey.Validation.emailInvalid)
        }
    }
}
```

### Text View with Localization

Use the `Text(localized:)` initialiser:

```swift
struct MyControl: View {
    var body: some View {
        VStack {
            Text(localized: LocalizationKey.Menu.file)
            Text(localized: LocalizationKey.Placeholder.search)
        }
    }
}
```

### Direct Service Access

For advanced use cases, access the service directly:

```swift
let service = LocalizationService.shared
let text = service.string(for: LocalizationKey.Button.ok)
```

## Language Switching

### Get Current Language

```swift
let current = LocalizationService.shared.currentLanguage
print(current.displayName)  // "English", "Deutsch", etc.
```

### Change Language

```swift
LocalizationService.shared.setLanguage(.german)
```

### Language Persistence

Language preferences are automatically saved per-app, in the
platform-idiomatic configuration directory:
- **macOS**: `~/Library/Application Support/<App>/language`
- **Linux**: `$XDG_CONFIG_HOME/<App>/language` (else `~/.config/<App>/language`)
- **Windows**: `%APPDATA%\<App>\language`

`TUI_CONFIG_DIR`, when set, moves it to `$TUI_CONFIG_DIR/<App>/language` on every platform.

`<App>` is the executable's (sanitised) process name, so each app keeps its own
preference. The saved preference is restored when the app restarts; with no
saved preference the language is detected, falling back to English.

Detection reads the POSIX locale variables first — `LANGUAGE`, then `LC_ALL`,
`LC_MESSAGES` and `LANG`, gettext's order — and then the system's preferred
languages. The environment comes first on every platform, including macOS,
because it is what a terminal user (or `ssh`, which forwards `LANG` and `LC_*`)
sets to say which language they want, and because off Darwin it is the only
real source: Foundation there reports a fixed `en-001` rather than any user
preference, so a `LANG=de_DE.UTF-8` machine used to start in English.

The neutral `C` locale means English, on Linux and macOS alike: where the
first of `LC_ALL`, `LC_MESSAGES` and `LANG` that is set is `C` or `POSIX`
(`C.UTF-8` too), the language is English and neither `LANGUAGE` nor the
system's preferred languages is read, so `LC_ALL=C myapp` gives untranslated
output, as it does for any gettext program. Dates and numbers then follow no
region.

The language set is the first one listed that TUI ships. Any listed ahead
of it that TUI does not ship — `LANG=pt_BR.UTF-8` — are still the user's
first choice: the app's own strings are read in them first (see below), so a
Portuguese app speaks Portuguese, and TUI's words fall back to English only
where the app does not spell them in Portuguese.

### Script and Region

A language is told apart by its script and its region. Each language the
user asks for is read under its full tag first and then its bare one: under
`LANG=pt_BR.UTF-8` your keys are looked for in `pt-BR`, then `pt`, then
English, so a `pt-BR.lproj` (or `pt_BR.lproj`) and strings registered as
`"pt-BR"` come before your `pt` ones, and a Portuguese user in Portugal reads
`pt-PT`'s. The same order holds everywhere a key is looked up: the
environment's languages, a subtree's `\.locale`, the translations you
register (under any spelling: `"zh_TW"`, `"zh-Hant"`) and your `.lproj`
folders. A language with two codes is one language: Norwegian Bokmål's `no`
and `nb`, say, so `no.lproj` serves `LANG=nb_NO.UTF-8`.

A script other than the language's own is a language of its own, by
Foundation's likely subtags: `zh_TW`, `zh_HK` and `zh-Hant` are Traditional
Chinese, which reads `zh-Hant` strings and never `zh`'s, as Foundation's own
matching gives it no `zh.lproj`. TUI's own Chinese is Simplified, so a
Traditional reader gets TUI's words in their next language, or English, and
your Traditional strings first. A POSIX locale can name the script after an
`@`: `sr_RS@latin` is `sr-Latn-RS`.

### Fallback Behaviour

String resolution goes language by language: the languages the user asked for,
then English, and last the key itself as-is. This ensures the UI always has
something to display, even with incomplete translations.

TUI's own English is compiled in as well as bundled, so where its
translation files cannot be read its words still read in English, not as their
keys. The files are in TUI's resource bundle (`TUI_TUIStrings`), which
`swift build` puts beside your executable; a program shipped without it runs,
with TUI's words in English whatever language the user asks for.

Within each language, who is asking decides the order:

- **Your keys** — `Text("greeting")`, `LocalizedString("greeting")`,
  ``LocalizationService/string(for:)-(String)`` — read the table the call
  names (`Text(_:tableName:bundle:comment:)`), the strings you registered,
  your `Localizable.strings` in that language's `.lproj`, and then TUI's own
  strings, so you can borrow TUI's translations. Writing out the default
  (`tableName: "Localizable"`, `bundle: .main`) is the same as leaving it off.
  A key that the table the call names lacks still reads the rest of this
  order, where SwiftUI shows the key itself: a deliberate difference (see <doc:DifferencesFromSwiftUI>).
- **TUI's own words** — its controls' labels, and the typed keys such as
  `LocalizedString(LocalizationKey.Button.ok)` — read the strings you
  registered, a table you name `TUI` (`TUI.strings` in your `.lproj`
  folders), and TUI's translation. Your `Localizable.strings` does not
  change them: a `button.ok` there is your key, not a request to change
  TUI's OK. To change one of TUI's words, register it or put it in
  `TUI.strings`.

The one exception is a word TUI has no translation of in that language — a
language TUI does not ship, such as Portuguese, or a key missing from one
it does: then your `Localizable.strings` is read for it before falling back to
English, because some of your words are better than none.

## Direct Access

`LocalizationService` is a shared service:

```swift
struct MyView: View {
    var body: some View {
        Text(LocalizationService.shared.string(for: LocalizationKey.Button.ok))
    }
}
```

Applications can also register their own translations, which win over the
framework's for matching keys:

```swift
LocalizationService.shared.register(translations: [
    "en": ["greeting.hello": "Hello"],
    "de": ["greeting.hello": "Hallo"],
])
```

The keys are languages, with a script or region where you need one: `"pt-BR"`
and `"pt"`, `"zh-Hant"` beside `"zh"` (see <doc:Localization#Script-and-Region>).

## Changing Language While the App Runs

``LocalizationService`` is safe to call from any thread:

```swift
DispatchQueue.global().async {
    LocalizationService.shared.setLanguage(.german)
}
```

Wherever it is called from — an event handler, a task, a queue of the app's
own — the running app draws again in the new language. So does registering
translations, which also throws away what the app had memoised, so a row
drawn with the old strings is drawn again. The app's run loop notes the app
with the service for the length of its run; translations registered before
the app runs ask nothing to be drawn, since the first frame is still to come.

## Troubleshooting

### String Not Appearing

- A key that isn't found is shown as it's written, so check its spelling first.
- Check the translation is registered, or in a `Localizable.strings` file in that language's `.lproj` folder.

### Wrong Language Showing

- Check which language is set: `LocalizationService.shared.currentLanguage`.
- Check which languages the environment asks for: `LANGUAGE`, `LC_ALL`, `LC_MESSAGES` and `LANG` come first, then the system's preferred languages.
- An `LC_ALL`, `LC_MESSAGES` or `LANG` of `C` or `POSIX` means English, whatever the rest say.
- Remember the saved preference: a language set with `setLanguage(_:)` is kept for the next run.

## See Also

- <doc:GettingStarted>
- <doc:TextStyling>
- <doc:EnvironmentVariables>
