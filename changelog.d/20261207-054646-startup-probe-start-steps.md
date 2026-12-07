type: Changed

**Startup probe and Opening debug panel on `base.start_steps`**: `--probe-start`, `plumetool startup`, and the Opening debug panel now read `base.start_steps` from process start. They report both the toolkit's steps (early device preload, window, interface font, renderer) and Plume's own steps, including worker file reads.
