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
  replacement only after releasing the instance lock. Setup's explicit request to open the installed copy is a separate
  handoff. The macOS bundle does not use Setup.
- Detach DevTools with the main window's live state after the last build, including when startup fails before submission.
  Keep the server for the shutdown worker even if the chore refuses or never starts. The worker consumes it before
  stopping the chores or joining any application pool.
- On macOS, close native panels on the interface thread before waiting for workers.
  Use the shutdown pump for joins and persistence. The pump serves native completions without dispatching application events or building a frame.
  Keep the hosts and app data alive until workers that borrow them have stopped.
  Bound each pump phase. Allow the three ten-second pool joins plus time for other cleanup. If the pump deadline expires
  after a worker starts, the process exits with status 124.
- Capture the final session before tearing down the dock. Write it after the I/O pool joins so an older snapshot cannot overtake it.
  Detach view, palette and file-picker persistence on the interface thread.
  Flush the detached storage, preferences, recent-file stores and log on a worker.
  Close the terminal views on the interface thread and wait for their cores on a worker after queued answers are discarded.
  If the final session capture or write fails, or the final preferences write fails, report failure and suppress
  Plume's restart on every platform. A replacement can restore only the last session that reached disk.
- If a shutdown worker cannot start or a join reaches its bound, report failure and retain any state that background work can still use.
  Do not resume event delivery or release an instance lock while an earlier process can still write.
  The startup probe reports shutdown errors on standard error because it has no program log.
- The native IPC test uses an isolated instance name. A client must receive acceptance for a valid envelope and refusal
  for an incomplete envelope. A client that arrives during the final writes must not become the owner.
  A queued reply must observe that Setup has detached when the shutdown worker discards the reply.
