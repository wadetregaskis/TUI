# Input, keys and gestures: how they came to be

One story per subject, each with the record of its decisions below it (see the
[Historical README](../README.md)). What terminals send is measured in
[Terminal compatibility survey.md](<../../Terminals/Terminal compatibility survey.md>); text
controls, the clipboard and undo are in [Text, editing and the clipboard](<../Text, editing and the clipboard/>).

| Story | What it covers |
|---|---|
| [The kitty keyboard protocol and modified keys](<The kitty keyboard protocol and modified keys.md>) | The protocol, ⌘ chords, legacy fallbacks, the quit chord, `ESC` and a byte as one Option chord (D1K, F2, INPUT, CORE2). |
| [How keys are named: shortcut symbols and spellings](<How keys are named - shortcut symbols and spellings.md>) | Shortcut symbols and their order, spellings, the status bar's keys (KS, B8, C4). |
| [Gestures, taps and the press a control takes](<Gestures, taps and the press a control takes.md>) | Gestures, distances, velocity, timing, double clicks, Shift-clicks, swipe actions (B89–B94, A48, F2, ST3, INPUT). **Owed:** B89, A48. |
| [Drag and drop](<Drag and drop.md>) | In-app drags, badges, table row drags, spring loading, sessions, keyboard drags (B10, B80, B82, B83, A53, BITEMS1). **Owed:** A53's carry mode, the three-party model. **Open:** DRAG-SELECTION. |
| [Keyboard drag-and-drop (2026-07 tabling)](<Keyboard drag-and-drop (2026-07 tabling).md>) | Earlier 2026-07 design note tabling general keyboard drag-and-drop between views, superseded by [Drag and drop](<Drag and drop.md>) (A53-KEYBOARD-DRAG). |
| [Large pastes and over-long input sequences](<Large pastes and over-long input sequences.md>) | The parser's give-ups removed (PASTE). |
| [Focus, focused values and the default focus](<Focus, focused values and the default focus.md>) | A reader's frame of lag, the preferred default, `@FocusedObject` declined (B34, B35, C9). |
| [Keys from another device, and the keys F1 lists](<Keys from another device, and the keys F1 lists.md>) | Posting a key through the whole input chain; an `onKeyPress` in F1's list (A-POSTKEY-1, A-KEYHELP-1). |
