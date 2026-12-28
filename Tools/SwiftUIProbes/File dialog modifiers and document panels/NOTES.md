# File dialog modifiers and a `DocumentGroup`'s own panels

**Question.** Do `fileDialogMessage`, `fileDialogConfirmationLabel` and `fileDialogDefaultDirectory`, placed on a
document's content, reach the Save, Save As and Open panels a `DocumentGroup` puts up itself?

**Answer.** No. They reach the panel of a `fileExporter` in that content, and nothing else.

| Panel | message | prompt | directory |
| --- | --- | --- | --- |
| Document Save, Save As | empty | "Save" | not the modifier's |
| Document Open | empty | "Open" | not the modifier's |
| The content's `fileExporter` | "PROBE-MESSAGE" | "PROBE-LABEL" | `/private/var/tmp`, the modifier's |

`filedialog.out` is the run with the modifiers; `filedialog-unmodified.out` the same program built with
`-D SCENE_ONLY`, which leaves them off: the document panels read the same in both, and the exporter's prompt is
its own "Export".

Each panel is listed twice because the program finds it both as a window and as its document window's sheet.
The directory column of the unmodified run is not evidence: it ran second, and AppKit remembered the folder the
first run's exporter was sent to. In the first run the document panels opened in the working directory, not in
the modifier's folder.

SwiftUI declares these modifiers on `View` only (macOS 26.2 SDK); it has no `Scene` forms.

**Run.** macOS 15.8 (Apple-silicon VM), Xcode 26.3's Swift 6.2.4 and macOS 26.2 SDK, 2026-12-27. The program
reads the `NSSavePanel` objects AppKit made and cancels each; it writes no file.

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 filedialog.swift \
    -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker Info.plist -o "$TMPDIR/filedialog"
"$TMPDIR/filedialog"
```

The Info.plist is linked into the binary so that the document controller knows the plain-text type without an
app bundle.
