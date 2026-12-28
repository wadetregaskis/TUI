# Open and Save Panels

Let people choose files and folders, and save documents, from inside the terminal.

## Overview

SwiftUI's `fileImporter` presents the system's open panel. A terminal has none, so TUI draws one, in a sheet as large as a page:

```swift
@State private var importing = false

Button("Open…") { importing = true }
    .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText, .json]) { result in
        if case .success(let url) = result { open(url) }
    }
```

`fileExporter` and `fileMover` work the same way. All three browse the machine the app runs on: over `ssh`, that's the remote one.

The panels are in the `TUIFilePanels` product, ``DocumentGroup`` in `TUIDocuments`, and the two modifiers below that draw pictures in `TUIFilePanelImages` and `TUIFilePanelsAppKit`. `import TUI` brings all but the last; <doc:ChoosingProducts> says which to list otherwise.

## What a Panel Shows

A panel lists a folder's items in a table, under the folder's path, with the
hidden-files switch and the buttons below. The table has Name, Size, Date
Modified and Kind columns, and sorts by any of them, folders first. Each name
follows an icon of its kind where the terminal draws emoji or SF Symbols, and a
folder is marked with a trailing `/` where it draws neither. In a narrow terminal
Kind gives way, then Date Modified, then Size, so that a name keeps its room.
It does so whatever the horizontal size class, Kind giving way first whichever
column the items are sorted by, where a table of your own keeps its sort column
first.
The path is a path control, as on a Mac: a segment per folder from `/`, or
from the home folder, written `~`, each a target of its own — a click goes
there, and with the focus on it <kbd>←</kbd> and <kbd>→</kbd> move among the
segments and <kbd>Space</kbd> goes to the one under the cursor. Where the
path's row is too narrow to keep some of the path beside the view switcher and
the Preview button, those two move to a row of their own below it. At the
`.regular` and larger control sizes a blank row sets the parts apart; under
`.controlSize(.small)` the panel is as dense as it can be.

Where a panel has more than one type, a pop-up under the folder lists them:
to open, "Show:" narrows the files that can be chosen to one of them, or
widens them to All Files; to save, "Format:" chooses the type to save as and
gives the name its extension. `fileDialogContentTypePicker(.visible)` shows it
for a single type too, and `.hidden` never:


```swift
Button("Open…") { importing = true }
    .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in /* … */ }
    .fileDialogContentTypePicker(.visible)
```

Items of a type the caller does not take are dimmed: the cursor lands on them,
but they can be neither selected nor chosen.

`fileDialogIcon(_:)` draws an app's own icon before each name, in the two
cells an emoji icon takes; its closure is given the item's URL and type, and
`nil` keeps the kind's icon. On macOS, `fileDialogSystemIcons()`, from
`TUIFilePanelsAppKit`, draws the Finder's where the terminal draws pictures (Ghostty,
kitty, iTerm2, WezTerm), and the kinds' icons elsewhere:

```swift
import TUIFilePanelsAppKit

Button("Open…") { importing = true }
    .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf]) { result in /* … */ }
    .fileDialogSystemIcons()
```

`fileDialogPicturePreviews()`, from `TUIFilePanelImages`, shows a selected picture in the preview column, where any other file shows its opening lines.

## Keys

The keys are a terminal file browser's: <kbd>↑</kbd> and <kbd>↓</kbd> move,
typing a name's first letters finds it, <kbd>Return</kbd> opens a folder or
chooses a file, <kbd>Space</kbd> selects (adding to the selection where several
may be chosen), <kbd>→</kbd> opens a folder in place and <kbd>←</kbd> closes
it, <kbd>Backspace</kbd> goes to the enclosing
folder and <kbd>~</kbd> to the home folder, and <kbd>Esc</kbd> cancels. A
double-click opens or chooses, and the ↰ button before the path goes up. <kbd>/</kbd>
turns the path into a field to type a path in, as at a shell prompt:
<kbd>Tab</kbd> completes it and <kbd>Return</kbd> goes there.

Finder's chords work too, ⌘ written as the app's `commandKey` says (⌃ by
default): <kbd>⌘2</kbd> and <kbd>⌘3</kbd> the list and the column view,
<kbd>⇧⌘P</kbd> the preview, <kbd>⌘↑</kbd> the enclosing folder and
<kbd>⌘↓</kbd> into the folder selected (or choosing the file, as Return
does), <kbd>⇧⌘G</kbd> the path field, <kbd>⇧⌘H</kbd>, <kbd>⇧⌘D</kbd>,
<kbd>⌥⌘L</kbd>, <kbd>⇧⌘O</kbd> and <kbd>⇧⌘A</kbd> home, Desktop, Downloads,
Documents and Applications where they exist, <kbd>⇧⌘N</kbd> New Folder,
<kbd>⇧⌘.</kbd> the hidden files and <kbd>⌘.</kbd> cancel. A text field keeps
a chord it reads as its own. Their Control stand-ins arrive as themselves
only under the kitty keyboard protocol — elsewhere Shift is lost on a
Control letter, ⌃2, ⌃3 and ⌃. have no keys of their own, and macOS keeps ⌃↑
and ⌃↓ for Mission Control — and not even there where the terminal keeps one
for itself, as Windows Terminal keeps ⌃⇧P, ⌃⇧N, ⌃⇧D, ⌃⇧A and ⌃⇧.. So the
status bar names a chord only where it arrives, and the typed keys above are
the route every terminal has: <kbd>=</kbd> too opens and closes the preview,
and the status bar names it wherever ⌃⇧P does not arrive.

## List, Columns and Preview

A switcher at the end of the path's row chooses between that list and a
column view, as Finder's view buttons do: a column for each folder on the way
to the one shown, side by side, <kbd>Return</kbd> or <kbd>→</kbd> opening a
folder as a new column and <kbd>←</kbd> or <kbd>Backspace</kbd> going back to
the one before. A folder selected shows its items in a column after its own,
and going up selects the folder come from, so the way back down stays in view
until another row is chosen. The panel opens in the view the last was left in,
kept in the app's storage.

While it shows, a preview of the item selected follows the folder: in the
list a pane behind a splitter, whose divider a drag moves, or ← and → once
<kbd>Tab</kbd> reaches it; in the column view a column of its own after a
file's folder. It shows a text file's opening lines — up to 250 of them, or
64 KiB, in a scroll view, then "…" and how much more the file holds — or the
app's preview (`fileDialogPreview(_:)`), then its name, kind, size and date.
A file of a text type is shown in any encoding, and a file of no known type
when it reads as UTF-8 text. It shows "No Selection" while there is no one
item to show. The Show Preview / Hide Preview
button after the view switcher, or <kbd>⇧⌘P</kbd> or <kbd>=</kbd>, opens and closes it. Until
the user does,
it is open where the folder has room for it beside a list that keeps its
Size and Date Modified — 82 cells, as in a terminal 90 columns wide — and
closed in a narrower panel, such as an 80-column terminal's; the user's
choice is kept in the app's storage beside the view.

The panel fills the terminal, as a sheet sized `.page` does, until the user
drags its right or bottom border, or its corner, to resize it. The width or
height the user sets is kept in the app's storage, an open panel's apart
from a save panel's, and each axis left alone goes on following the
terminal.

## What Happens When the Panel Closes

The callbacks come in SwiftUI's order: `isPresented` becomes `false`, then
`onCompletion` hears the choice; a cancellation clears the binding and calls
`onCancellation`, never `onCompletion`. The panel opens on the folder the app
was started from, and later on the folder of the last choice, while it is there. It browses the
machine the app runs on — over `ssh`, the remote one, and then a notice
at the top of the panel (right-aligned beside the dialog message if one is
shown, or centred on its own first line otherwise) says so: "You are browsing
the file system on *host*, not your local machine." It shows where TUI has evidence that the user is elsewhere (an
ssh or mosh session, or a tmux client attached from one), not where it cannot
tell (inside GNU screen or zellij); `fileDialogRemoteNotice(.hidden)` turns it
off, and `.visible` shows it where TUI cannot tell as well.

## Moving and Saving

`fileMover` presents the same panel titled Move, to choose a folder, opening
on the folder that holds the file and later, as every panel does, on the
folder of the last choice: Move moves the file (or files) into the folder
selected, or the one shown, and
`onCompletion` hears the new URLs, or the error — an item of the same name
already in the folder is one.

`fileExporter` presents the panel titled Save, with a name field above the
folder, offering `defaultFilename`, else the item's suggested name, else
Untitled; Return in
the field saves, a name without the type's extension is given it, and saving
over a file asks first. The item is exported through its
`transferRepresentation` — on Apple platforms, since `Transferable` is
CoreTransferable's — and `fileExporterFilenameLabel(_:)` labels the field.

```swift
.fileExporter(isPresented: $exporting, item: note, contentTypes: [.plainText]) { result in
    if case .success(let url) = result { print("Saved to \(url.path)") }
}
```

A `FileDocument` exports the same way, written through its
`fileWrapper(configuration:)`, on Linux and Windows as well, where `FileWrapper` is TUI's:

```swift
.fileExporter(isPresented: $exporting, document: TextFile(text: draft), contentType: .plainText,
              defaultFilename: "Draft") { result in /* … */ }
```

Two exporters of TUI's own save on every platform without either: one takes
`contents:`, a value's bytes (`Data`, or a `String` as UTF-8, or a type of
yours that conforms to ``FileExportContents``), and the other `encoding:`, any
`Encodable` value, written as JSON unless the type is a property list:

```swift
.fileExporter(isPresented: $exporting, contents: draft, contentType: .plainText,
              defaultFilename: "Draft") { result in /* … */ }
.fileExporter(isPresented: $exportingSettings, encoding: settings,
              defaultFilename: "Settings") { result in /* … */ }
```

## An App That Is a Document

For an app that edits one kind of file, ``DocumentGroup`` does all of this: it
puts New, Open…, Save and Save As… in the File menu, through these panels, and
asks before unsaved changes are lost. SwiftUI's document apps compile as written.

```swift
@main
struct TextEdit: App {
    var body: some Scene {
        DocumentGroup(newDocument: TextFile()) { file in
            TextEditor(text: file.$document.text)
        }
    }
}
```

A terminal has one window, so one document is open at a time, and opening
another replaces it, after that question. `swift run DocumentEditor` is the
example above, the whole of it.

Save never changes a file's format without asking. If a document was read as a
type its `writableContentTypes` leaves out, Save says that the file can't be
saved as it is, and what it can be saved as instead; the person then replaces
the file, saves a separate one, or cancels. An app that writes every type it
reads is never asked.

An editor that converts its document, a property list to JSON say, tells TUI
by setting the configuration's `contentType`, a binding TUI adds beside
SwiftUI's `document`, `fileURL` and `isEditable`:

```swift
DocumentGroup(newDocument: SettingsFile()) { file in
    SettingsEditor(document: file.$document)
        .toolbar {
            Button("Convert to JSON") {
                file.document.convertToJSON()
                file.contentType = .json
            }
        }
}
```

The document is then edited. Save says what will happen and asks first: the
document is written beside the original under the new extension,
`settings.plist` as `settings.json`, and that is its file from then on. If
there's already a file of that name, it asks before replacing it. Then it asks
whether to keep the original or move it to the Trash; nothing is ever deleted
outright. (On Windows the original is simply kept.) Save As… proposes the new
extension. A type the document doesn't list in `writableContentTypes` is
ignored.

The `fileDialog` modifiers below dress a document app's Open and Save panels
too, written on the `DocumentGroup` scene. On a scene they are TUI's own;
SwiftUI has them on a view only. Written inside the document's view they
dress the panels that view presents, an importer of its own say, and leave
the document's Open and Save panels alone.

```swift
DocumentGroup(newDocument: TextFile()) { file in
    TextEditor(text: file.$document.text)
}
.fileDialogMessage("Choose a note")
.fileDialogCustomizationID("notes")
```

A save that fails says why, and offers Save As…, so the changes can go to
another file. Cancel leaves the document open, still edited.

Sometimes another file is no help: the text has a character the file's
encoding cannot hold, say. Then let the error offer the way on. Throw one that
conforms to Foundation's `RecoverableError` and `LocalizedError` from
`fileWrapper(configuration:)` or `snapshot(contentType:)`, and the alert shows
its description and recovery suggestion, with its recovery options as buttons
in place of Save As…:

```swift
/// The editor's way to the open document: it sets `apply` to a closure that
/// edits through its binding, and says whether that worked.
@MainActor
final class FixBox {
    var apply: (Int) -> Bool = { _ in false }
}

struct UnencodableText: RecoverableError, LocalizedError {
    let fix: FixBox

    var errorDescription: String? { "The file's encoding has no “→”." }
    var recoverySuggestion: String? { "Convert the file to UTF-8, or remove the character." }
    var recoveryOptions: [String] { ["Convert to UTF-8", "Remove the Character"] }

    func attemptRecovery(optionIndex: Int) -> Bool {
        MainActor.assumeIsolated { fix.apply(optionIndex) }
    }
}
```

Return takes the first option, the arrows and Tab reach the others, and
Escape is Cancel, which the alert adds itself. The option chosen goes to
`attemptRecovery`, on the main actor. Answer `true` and the document is saved
once more; a quit that waited on the save still waits. Answer `false`, or let
that second save fail, and the usual alert comes, with Save As… and Cancel.

The error is thrown from a copy of the document, so it needs a way to the one
on screen: the document carries the `FixBox`, hands it to the error it throws,
and the editor fills it in.

## Customising the Panel

The `fileDialog` modifiers customise the panel, written outside the modifier
that presents it, as with SwiftUI:

```swift
.fileImporter(isPresented: $importing, allowedContentTypes: [.pdf], allowsMultipleSelection: true) { result in
    // …
}
.fileDialogMessage("Choose the PDFs to combine")
.fileDialogConfirmationLabel("Combine")
.fileDialogDefaultDirectory(documents)
.fileDialogBrowserOptions(.includeHiddenFiles)
.fileDialogCustomizationID("combine")
```

The message is a line above the folder and the label the confirmation
button's. `.includeHiddenFiles` starts the hidden-files switch on (the user's
choice on the switch is kept in the app's storage, as the view and preview are)
and `.enumeratePackages` opens a package as a folder. `fileDialogURLEnabled(_:)`
dims, and refuses, the items whose URL its predicate rejects, and
`fileDialogImportsUnresolvedAliases(true)` hands back a chosen link rather
than what it leads to. With a `fileDialogCustomizationID(_:)` the panel keeps
the folder it was left in, and its view, preview and hidden-files settings,
under that identifier in the app's storage, and opens there next time, launches
later included.

## File Types

`allowedContentTypes` takes UniformTypeIdentifiers' `UTType` on Apple
platforms (import that module where you name the type, as beside SwiftUI);
where the framework does not exist, `TUIFilePanels` declares a `UTType` of
its own with the same spelling and the common types, so the code compiles
unchanged on Linux and Windows. Type a file of your app's own by its extension with
`UTType(filenameExtension:conformingTo:)`, which works everywhere.

## See Also

- <doc:Presentation>
