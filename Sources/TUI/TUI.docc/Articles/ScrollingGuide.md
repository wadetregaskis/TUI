# Scrolling

Scroll content that doesn't fit, jump to a place from your code, and choose how scroll bars look.

## Overview

You'll start with a plain ``ScrollView``, then move it from code, and finish with its scroll bars.

```swift
struct LogView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading) {
                ForEach(1...200, id: \.self) { line in
                    Text("Line \(line)")
                }
            }
        }
    }
}
```

A scroll view takes the space it's given and shows as much of its content as fits. When the content doesn't fit, a scroll bar appears, and people can scroll it in the ways they'd expect:

| Input | What it does |
|---|---|
| Up and Down | One row |
| Page Up and Page Down | One screenful |
| Home and End | The very top and bottom |
| Mouse wheel | Three rows at a time, wherever the keyboard is |
| Clicking the scroll bar | A screenful towards the click |
| Dragging the scroll bar's thumb | Follows the mouse |

The keys work while the scroll view has the keyboard, so press Tab to reach it if another control has it. A scroll view whose content fits is skipped by Tab, since there's nothing to scroll.

Scrolling moves whole rows and columns. There's no momentum and no bounce.

## Scrolling sideways, or both ways

Give the scroll view the directions you want:

```swift
ScrollView(.horizontal) {
    Text("A long line that needs more room than it has, so that you scroll sideways to read it.")
        .fixedSize()
}
```

Use `[.horizontal, .vertical]` for both, and Left and Right will scroll too. A mouse wheel scrolls sideways with a sideways swipe on a trackpad, or with Shift held down in terminals that pass that on.

## Long content

A plain ``VStack`` inside a scroll view draws all of its rows on every frame, which is fine for a few thousand of them at most. For more, use a ``LazyVStack``, which draws only the rows that show:

```swift
ScrollView {
    LazyVStack(alignment: .leading) {
        ForEach(rows) { row in
            Text(row.name)
        }
    }
}
```

If people will select rows or act on them, use a ``List`` instead, which is built for that. See <doc:ListGuide> and <doc:CollectionViews>.

The content is as tall as it is, not as tall as the scroll view: a ``List``, a ``Table``, a ``TextEditor``, a grouped ``Form`` or a ``ScrollView`` inside takes its content's height, and the outer scroll view scrolls it, drawing only what shows wherever it stands, under a title or between other views. A ``Spacer``, a ``Color`` or a ``GeometryReader`` in the content takes its least height there, as in SwiftUI, so short content no longer spreads down the screen; give a view `.containerRelativeFrame(.vertical)` to make it the scroll view's height, or a `.frame(height:)` to give it one.

## Jumping to a place from code

Wrap the scroll view in a ``ScrollViewReader`` to get a proxy that can scroll to any row by its id:

```swift
struct Chapters: View {
    var body: some View {
        ScrollViewReader { proxy in
            VStack(alignment: .leading) {
                HStack {
                    Button("Top") { proxy.scrollTo(1, anchor: .top) }
                    Button("Middle") {
                        withAnimation { proxy.scrollTo(25, anchor: .center) }
                    }
                    Button("Bottom") { proxy.scrollTo(50, anchor: .bottom) }
                }
                ScrollView {
                    LazyVStack(alignment: .leading) {
                        ForEach(1...50, id: \.self) { line in
                            Text("Line \(line)")
                        }
                    }
                }
            }
        }
    }
}
```

- The id is the one that `ForEach` uses for the row. Here, that's the number itself.
- The anchor says where the row lands: `.top`, `.center` or `.bottom`. With no anchor, the view moves just far enough to show the row, and doesn't move at all if it's already showing.
- Inside `withAnimation`, the view glides to the row, a line at a time.
- An id that doesn't exist does nothing.

## Keeping the position in state

When you also want to know where the view is, hold a ``ScrollPosition`` in your state. Writing to it scrolls the view. Reading it tells you which row is at the top, even after people scroll for themselves.

```swift
struct Pages: View {
    @State private var position = ScrollPosition(idType: Int.self)

    private var topRow: String {
        position.viewID(type: Int.self).map(String.init) ?? "none"
    }

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Button("Start") { position.scrollTo(edge: .top) }
                Button("End") { position.scrollTo(edge: .bottom) }
                Button("Line 30") { position.scrollTo(id: 30, anchor: .top) }
            }
            Text("Top line: \(topRow)")
            ScrollView {
                LazyVStack(alignment: .leading) {
                    ForEach(1...50, id: \.self) { line in
                        Text("Line \(line)")
                    }
                }
            }
            .scrollPosition($position)
        }
    }
}
```

To only deal with the row's id, bind that directly: `.scrollPosition(id: $topRow)` with `@State private var topRow: Int?`. Writing `topRow` scrolls to that row, and it keeps the id you wrote until the user scrolls; from then on it reads the row at the top.

## Following new content

For a log or a chat, where new lines arrive at the bottom, anchor the scroll view there. It opens at the end and stays at the end as lines are added. If someone scrolls up to read, it stays where they put it, and follows again once they return to the bottom.

```swift
ScrollView {
    LazyVStack(alignment: .leading) {
        ForEach(rows) { row in
            Text(row.name)
        }
    }
}
.defaultScrollAnchor(.bottom)
```

Content too short to fill the view sits at the bottom too, and grows upwards, like a chat. For a log that starts at the top instead, state only the two roles you want:

```swift
ScrollView {
    LazyVStack(alignment: .leading) {
        ForEach(rows) { row in
            Text(row.name)
        }
    }
}
.defaultScrollAnchor(.bottom, for: .initialOffset)
.defaultScrollAnchor(.bottom, for: .sizeChanges)
```

## Scroll bars

When the content overflows, a scroll bar sits beside it, in a column of its own. Your content has one column less while it's there. (A horizontal bar has a row of its own, below the content.) The bar shows where you are, and that there is more to see.

To give the content that column back, and see the bar only when it's likely to be wanted:

```swift
ScrollView { content }
    .scrollIndicatorPlacement(.overContent)
```

The bar is then drawn over the content's last column while the pointer is over the view, and goes when the pointer leaves. While the focus is in the view (on the view itself, or on a control or a scrolling view inside it), the bar sits beside the content, so a keyboard user can see where they are without the bar covering anything. Moving the focus around inside the view leaves the bar where it is, so the content is laid out again only when the focus comes in and when it leaves. A scroller the keyboard can never focus, such as the one a menu too tall for the screen scrolls its items in, keeps its bar beside its content all the time, so you can see there is more without a mouse.

This is TUI's own setting, and like the two below it applies to every scrolling view inside the one you write it on.

To change whether it's there:

```swift
ScrollView { content }
    .scrollIndicators(.hidden)     // never shown, but it still scrolls
```

`.visible` keeps it showing even when nothing overflows (placed over the content, still only while the pointer is over the view or it holds the focus), and `.automatic` is the default.

To say how much is hidden rather than show where you are, use text instead of a bar. It works on the vertical axis of a scroll view, and on lists and tables:

```swift
ScrollView { content }
    .scrollIndicatorStyle(.text)   // "35 more lines below"
```

The words are in the language of the view's `\.locale` ("35 weitere Zeilen unten" in German), and drop away to fit a narrow view, the count last of all.

`.scrollbar` is the default; write it further in to bring the bar back under a `.text` set higher up.

Both of these apply to every scrolling view inside the one you write them on, so writing them once at the top of your app changes them all.

## Advanced

**The look of the bar.** ``View/scrollbarArrows(_:)`` chooses `.none`, `.single` or `.double` end arrows. ``View/scrollbarProportionalThumb(_:)`` chooses between a thumb that shows the visible share, and a thumb one cell long. ``View/scrollbarWidth(_:)`` and ``View/scrollbarSpacing(_:)`` set its width and the gap before it, and ``View/scrollbarClickBehavior(_:)`` with `.jump` makes a click on its track jump to that place.

**Snapping.** ``View/scrollTargetBehavior(_:)`` with `.paging` scrolls a screenful at a time. With `.viewAligned` and ``View/scrollTargetLayout(isEnabled:)`` on the stack, it stops at the edges of rows.

**Reacting to scrolling.** ``View/onScrollGeometryChange(for:of:action:)`` tells you when the offset or content size changes, to dim a header or load more rows, say.

**Staying out of the way.** ``View/safeAreaInset(edge:alignment:spacing:content:)-(VerticalEdge,_,_,_)`` adds a line that stays put, with the rows scrolling above it. ``View/scrollDisabled(_:)`` stops the view scrolling, while its content still works.

**Gliding keys.** ``View/scrollKeyboardAnimation(_:)`` makes Page Up, Page Down, Home and End glide rather than jump.

## See Also

- <doc:CollectionViews>
- <doc:LayoutSystem>
- <doc:MouseAndGestures>
