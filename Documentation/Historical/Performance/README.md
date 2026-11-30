# Performance: how it came to be

One story per subject: the problem, what was measured and considered, what the owner and the
lanes decided and when, where it stands, and what a future reader should watch for, with the
record of each decision below it in the words of the day. The current tools are described in
[`Sources/Stress/README.md`](<../../../Sources/Stress/README.md>) and
[`Tools/Profiling/README.md`](<../../../Tools/Profiling/README.md>); dated performance passes are in
[Performance](<../../Performance/>).

| Story | What it covers |
|---|---|
| [Framework controls beside a live timeline](<Framework controls beside a live timeline.md>) | Why a `List` and a `Button` beside a running `TimelineView` drew themselves whole at every entry (profiled 2026-11-19: about a fifth of a launcher's frame), the memo at their own identity built for an unfocused control (B-TLCTRL-1), the `.background { TimelineView }` composite kept across entries (B-TLCTRL-2, three quarters of that frame), and the options for a focused one. **Open:** A-TLCTRL-1. |
| [The root under a pushed screen (NAV-HIDDEN)](<The root under a pushed screen (NAV-HIDDEN).md>) | Why a `NavigationStack`'s root, drawn off-screen under a pushed screen, was 42.6% of `session/notes` (profiled 2026-11-29): its rows, `NavigationLink`s, could not be re-checked after its body ran; what SwiftUI does with a covered root (measured), the options priced, a link to a value re-checked by its value and label (-86% on `app-shapes/nav-hidden`), and the minimum-length gate; RECHECK-FIELDS' survey of what else keeps rows from a re-check, and COMPOSED-ROWS' rows composed through the framework's wrappers, compared by their parts (-36% on `app-shapes/chat-eager`), and WINDOW-KEY's scroll window withheld from an eager column's rows, which never read it; A-NAVHIDDEN-1 (b), 2026-11-30: a covered root's lazy containers draw no rows (-27% `session/notes`, -62% `nav-hidden`). |
| [Served rows run their rebuilt actions (FRESH-CLOSURES)](<Served rows run their rebuilt actions (FRESH-CLOSURES).md>) | Why a `Button` row could not be served after its parent's write (its registrations replay the action it was drawn with), the options priced, the action slot built for a `Button` that is a whole row (no change of behaviour; `session/residual` -1.6%), why the survey's count of stores overstated the prize, and what is left: gestures, presentation modifiers, bound fields. |
| [Swift optimisation tips, audited (2026-11)](<Swift optimisation tips, audited (2026-11).md>) | The Swift project's optimisation tips set against TUI (2026-11-28): which were already applied or measured and declined, what a frame spends in the runtime, what a two-module toy shows the compiler serialises across a module, and the candidates ranked, the unretained identity walks among them. |
| [A declarative perf-case table](<A declarative perf-case table.md>) | The design (2026-11-14) for stating hundreds of performance cases as rows (composition, container, size, count, script) run by `Stress`, every case counted in the gate against recorded counts and only marked cases timed, five lanes. **Open:** A-PERFCASE-1 to 3. |
