# Deferred content lifetime

Uses actual pane hosts and content inside an FMX application, without network,
database or shell activity. Each of CloseTab, CloseActive, content RequestClose
and closing one split leaf is exercised with four destruction orders:

- Content owner destroyed before queue processing.
- Host destroyed while external content ownership remains alive.
- Content explicitly freed before queue processing.
- An earlier callback destroys the owner in the same CheckSynchronize batch.

Checks deferred destruction, immediate detach, surviving split peer, exactly
one destruction and clean final queue drain. Final Windows and native Mac runs
pass84 checks plus `DEFERRED CONTENT LIFETIME EXIT PASS`.

Build `DeferredContentLifetimeSmoke.dproj` under a configured RAD Studio shell.
Use separate EXE/DCU outputs for each platform. Before starting, set
LOCALAPPDATA on Windows or XDG_DATA_HOME on POSIX to `<new-output-root>/profile`.
Also isolate XDG_CONFIG_HOME and XDG_CACHE_HOME on POSIX. The one CLI argument is
the absolute new output root; an existing result.log is rejected. Use an outer
20-second process deadline. The fixture shows only synthetic controls.

The previous raw-pointer callbacks are unsafe after owner destruction. They are
not deliberately executed against freed objects as an original-source baseline.
The corrected behavior uses FMX Release and its early free notifications.
