type: Fixed

**Keep the window responsive during startup and shutdown**: Plume prepares the preferences writer and resolves the dialog history path on a worker. Linux and Windows process desktop completions while Plume saves the session and preferences. If a final save fails, Plume reports the failure and skips restart.
Plume retries preferences that were not yet queued and reports write errors even when the window is idle.
