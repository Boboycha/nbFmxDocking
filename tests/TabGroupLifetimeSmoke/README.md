# Tab group button lifetime regression

The fixture drags two single-pane tabs into an existing split group using the
real tab button handlers. It calls `TControl.MouseUp` so FMX also executes the
code following `OnMouseUp`. No network connections are made.

A free-notification observer checks that the source button stays alive until
the event returns, detaches immediately, and is released by the next timer
tick. The group must gain each pane exactly once. The fixture also destroys a
host while a deferred button release is pending.

Run the executable with an absolute output log path. Success requires exit
code zero and both `TAB GROUP LIFETIME PASS` and `TAB GROUP LIFETIME EXIT PASS`.
The optional `--event-only` switch calls just the event handler: this detects
the original premature destruction deterministically without executing FMX
code against the freed button.

Build `TabGroupLifetimeSmoke.dproj` with RAD Studio for Win64 or OSXARM64.
The original immediate `FTabButtons.Clear` fails with
`Tab button freed inside its MouseUp event` in event-only mode.
