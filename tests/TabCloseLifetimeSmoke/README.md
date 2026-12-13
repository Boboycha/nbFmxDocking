# Deferred tab-close lifetime

Runs real tab close-button MouseDown/MouseUp dispatch inside FMX, without network,
database or shell activity. Deferred timing remains observable after the whole
mouse dispatch returns.

Checks normal/duplicate requests, initial and late close vetoes, split-group
vetoes, owner/host destruction before delivery and in the same extracted queue
batch, sibling-host isolation, index shifts, removed-tab replacement, stale
button events and invalid indices. Permission callbacks also change tab indices,
remove split siblings and destroy the host; the request must resolve current
identity/members or cancel safely. Queued state retains no host ownership and
tab identities are transient, without changing workspace formats.

Windows and native Mac each pass86 checks plus `TAB CLOSE LIFETIME EXIT PASS`.
Use separate EXE/DCU outputs for each platform when building this project under
a configured RAD Studio shell. The CLI requires a new absolute output root.
Before launch, set LOCALAPPDATA (Windows) or XDG_DATA_HOME (POSIX) to exactly
`<root>/profile`; also isolate XDG_CONFIG_HOME and XDG_CACHE_HOME on POSIX. The
fixture writes result.log and rejects a previous result. Use an outer deadline.

Safe original-source probes use a separate `BaselineSource` directory and clean
EXE/DCU outputs:

- `--expect-stale-index`: old handler raises for an invalid button index.
- `--expect-late-veto`: old queued request closes despite a newly set veto.
- `--expect-stale-button`: old detached button closes a replacement tab.

These modes keep the original host alive until its callbacks finish. They do
not execute an original callback against a freed host. The default mode is for
the corrected code, including same-batch cancellation after owner destruction.
The Mac harness explicitly drains the queued Cocoa stop after Terminate so
logical PASS and clean application exit are both required.
