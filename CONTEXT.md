# Deck

Terminal presentations from Markdown using PowerShell 7.4+ and Spectre.Console.

## Language

**Progressive bullet**:
A list line starting with `* ` that is revealed one at a time during forward navigation, as opposed to a static bullet (`- `) which appears all at once. Tracked per slide by a visible count.
_Avoid_: step bullet, reveal bullet

**Upcoming progressive bullet**:
A **progressive bullet** whose audience reveal has not occurred.
_Avoid_: hidden bullet

**Presenter process**:
The process that owns authoritative navigation state and speaker notes during presenter view. It controls the current slide and visible progressive-bullet count.
_Avoid_: controller process, master process

**Audience process**:
The process that renders audience-facing slides from absolute navigation state supplied by the presenter process.
_Avoid_: client process, slave process

**Sanitized presentation**:
The parsed deck content and settings supplied to the audience process during presenter view. It excludes speaker notes.
_Avoid_: audience deck, public deck

**Audience synchronization**:
The audience process has acknowledged completion of rendering the presenter process's current absolute navigation revision. A newer revision may supersede a stale revision that is still pending.
_Avoid_: event delivery, lockstep rendering

**Navigation revision**:
A monotonically increasing identifier for an absolute slide index and visible progressive-bullet state issued by the presenter process.
_Avoid_: event number, delta version

**Fade**:
De-emphasizing an already-revealed progressive bullet that is no longer the current point, by rendering it at reduced prominence instead of full intensity. Controlled by `fadeBullets` and `fadeColor`; applies to content, image, and multi-column slides.
_Avoid_: dim (the mechanism, not the feature), hide, grey-out

**dim**:
The default fade rendering: the Spectre `dim` style (ANSI SGR 2 faint), which lowers the luminosity of whatever foreground color the text already has. Adaptive; not a fixed color.
_Avoid_: grey, faint color

**fadeColor**:
An optional named Spectre color that, when set, is used as the fade tone *instead of* `dim`. A fixed, non-adaptive tone.
_Avoid_: fade style, dim color

**Speaker notes**:
Presenter-only prose attached to a slide. Authors write one or more `<!-- [NOTES] ... -->` comments; Deck combines them in source order and excludes them from audience content.
_Avoid_: presenter notes, private comments

**Slide-content pane**:
The presenter-view region that displays the current slide's non-title content.
_Avoid_: body pane, audience pane

**Speaker-notes pane**:
The presenter-view region that displays the current slide's speaker notes.
_Avoid_: notes column, presenter-notes pane
