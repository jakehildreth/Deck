[Back to README Digging Deeper](../README.MD#digging-deeper)

# Presentation navigation

Use these controls during an ordinary `Show-Deck` presentation. For presenter-only controls, notes scrolling, and audience behavior, see the [presenter view guide](presenter-view.md#navigate-and-read-notes).

## Ordinary controls

| Action | Keys |
|---|---|
| Forward | Right, Down, Space, Enter, `n`, Page Down |
| Backward | Left, Up, Backspace, `p`, Page Up |
| Exit | Escape, `q`, Ctrl+C |
| Help | `?` |

The first slide shows a `[press ? for help]` hint in place of pagination.

## Navigate progressive bullets

Forward navigation reveals one upcoming progressive bullet before advancing to the next slide. Backward navigation hides one revealed progressive bullet before entering the previous slide with all of its progressive bullets shown. A forward-entered slide starts with no progressive bullets revealed.

Run the [progressive-bullet example](../Examples/Features/BulletTest.md) to compare progressive and static bullets:

```powershell
Show-Deck -Path ./Examples/Features/BulletTest.md
```

See [Add bullets](slide-authoring.md#add-bullets) for progressive and static authoring syntax.

## End of Deck

After the last slide, forward navigation shows an **End of Deck** screen. Press any backward key to return to the final slide, or press Escape, `q`, or Ctrl+C to exit.

Run the [final-slide example](../Examples/Features/LastSlide.md) to try this behavior:

```powershell
Show-Deck -Path ./Examples/Features/LastSlide.md
```

## Start at a selected slide

Use `-StartSlide` to begin at a specific slide:

```powershell
Show-Deck -Path ./presentation.md -StartSlide 5
```

Slide numbers are one-based. Valid values are `1` through the total number of slides. Defaults to `1`, the first slide. A value of `0` resets to slide `1`. Values greater than the total slide count produce a terminating validation error before the presentation starts.

Try this with the [comprehensive example](../Examples/ExampleDeck.md):

```powershell
Show-Deck -Path ./Examples/ExampleDeck.md -StartSlide 5
```
