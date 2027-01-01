# Window lifetime

- Finder delivers literal document paths to the native host. A command-line start must claim the instance or receive an acknowledgement from the owner.
  A rejected or oversized launch must fail. Starting another writer can overwrite the running owner's session.
  The launch envelope preserves the activation token, file names and caret positions without treating file-name bytes as separators.
  Reserve the reply before acknowledging it. Use the same host queue as other replies so the launch keeps its place beside Finder events, drops and session restore.
- Refuse IPC Quit while an acknowledged launch still waits for the UI or the open queue. Keep its admission slot until
  the last path and folder are applied. An admitted Quit closes IPC launch admission before the next request can arrive.
  If posting Quit fails, release its reservation. If the person cancels the unsaved-changes prompt, reopen admission.
- End admission before waiting for a worker. Close the instance listener and every host post queue.
  Closing a post queue releases blocked producers. A queued answer that never runs must release its payload.
  Keep the instance lock through the final writes so a new process cannot read an incomplete session.
- Detach Setup on the interface thread after closing posts. Remove its preference watch and release its renderer resources
  while they are still valid. Finish the same Setup object on the worker, including uninstall cleanup. Start any
  replacement only after releasing the instance lock and completing the final saves. The macOS bundle does not use Setup.
- Detach DevTools with the main window's live state after the last build, including when startup fails before submission.
  Keep the server for the shutdown worker even if the chore refuses or never starts. The worker consumes it before
  stopping the chores or joining any application pool.
- Capture window placement and the session on the interface thread. Then withdraw all hosts before the first wait.
  Trame closes all post queues and detaches frame callbacks before it dismisses native panels or unmaps a window.
  This includes detached windows and windows with a native close request.
  Withdrawal keeps the hosts and render surfaces alive. On Wayland, Trame removes the window role and keeps the
  surface until the renderer releases it.
  On all three platforms, run the shutdown pump on the main thread. It serves native completions during joins and
  persistence without dispatching application events or building a frame.
  Keep the hosts and app data alive until workers that borrow them have stopped.
  Admit one watchdog on the main thread before changing shutdown state or withdrawing hosts.
  Keep it armed across native teardown, worker drain and storage flush. The 45-second bound gives the final draft writes
  and terminal teardown time to finish within the same budget. Drafts must reach disk after earlier writes drain.
  Terminal cores can still be closing processes after their grids disappear. A blocked disk or terminal cannot hold
  the quit open indefinitely. The bound is a failure limit, not a shutdown target.
  Each pump phase inherits the same absolute deadline. A shorter worker bound can only reduce it.
  Reuse the original start time when retrying admission. A refused admission leaves the app untouched.
  If the deadline expires after admission, the process exits with status 124.
  Begin host retirement on the interface thread. If the host still has borrowers, wait on a worker under that deadline.
  Finish native destruction on the interface thread before flushing storage.
- Capture the final session before tearing down the dock. Write it after the I/O pool joins so an older snapshot cannot overtake it.
  Detach view, palette and file-picker persistence on the interface thread.
  Flush the detached storage, preferences, recent-file stores and log on a worker.
  Join the preferences writer even if the host fails to open. Before launch admission succeeds, no UI change can
  publish preferences. If listener startup consumes the claim and fails, closing the untouched mirror needs no write.
  Close the terminal views on the interface thread and wait for their cores on a worker after queued answers are discarded.
  If the final session capture or write fails, or the final preferences write fails, report failure and suppress
  Plume's restart on every platform. A preference notification does not clear the final write failure.
  Preserve every draft that reached disk if launching the replacement fails. Report that failure to the caller.
  An unavailable Config or State folder has no fallback. Ask before quitting with edits when State is unavailable.
  Report unsaved preferences or drafts at quit.
  Offscreen starts without explicit paths intentionally keep their data in memory.
- Bind the preferences writer to the main window when the worker hands over the app. A ready retry or a failed write
  wakes the normal turn, even without input. Check the writer after the last frame because the frame can consume
  its wake before returning. The saver holds the wake target until it joins.
- Leaving Settings cancels the remaining import rows and commits pending fields. Explicit closes do this before closing
  the view. For a close owned by Trame, observe the closed view at the end of the same build before drawing.
  Changing its presentation keeps Settings open. Escape still cancels a ruler or language-provider draft first.
- If a shutdown worker cannot start, report failure and retain any state that background work can still use.
  Do not resume event delivery or release an instance lock while an earlier process can still write.
  The startup probe reports shutdown errors on standard error because it has no program log.
- The native IPC test uses an isolated instance name. A client must receive acceptance for a valid envelope and refusal
  for an incomplete envelope. A client that arrives during the final writes must not become the owner.
  A queued reply must observe that Setup has detached when the shutdown worker discards the reply.
