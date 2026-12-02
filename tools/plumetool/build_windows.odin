package plumetool

import "core:fmt"
import "core:os"
import toolbox "gt:toolbox"

// Places WARP 1.0.22 (Shader Model 6.9, fetched by build_native -> tk fetch_d3d12) beside the test executables in
// build/ so Windows CI runners with an older system d3d10warp.dll run D3D12 SM 6.9 tests; RELEASE_FILES never ships it.
prepare_windows_warp :: proc(p: toolbox.Project) -> bool {
	src := fmt.tprintf("%s/build/d3d10warp.dll", toolbox.toolkit_dir(p))
	if !os.exists(src) { return true }
	_ = os.make_directory_all(toolbox.BUILD_DIR)
	dst := fmt.tprintf("%s/d3d10warp.dll", toolbox.BUILD_DIR)
	if err := os.copy_file(dst, src); err != nil && !os.exists(dst) {
		fmt.eprintfln("prepare: %s cannot be copied to %s: %v", src, dst, err)
		return false
	}
	return true
}
