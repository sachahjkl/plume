// What plume's licence is to the toolkit's licence package (gt:licence, docs/licence.md): its name in the payload, its
// key's tag, what its signatures cover, its file and its edition. The program checks with it (licence.odin), plumetool
// signs and checks with it (plumetool licence).
package plume_licence

import licence "gt:licence"

PRODUCT :: licence.Product{
	name           = "plume",
	title          = "Plume",
	version_tag    = "PLUME1",
	sign_context   = "plume-licence-v1\n",
	file_extension = ".plumelicence",
	public_key     = "knAh4L4O-6ztaVjqgXNx4fLq3H__CLL1oIGg0AMHTKs",
	// (the development pair: its seed is public on purpose, plumetool's dev_seed)
	dev_public_key = "Kq1Fjr2NO86x6jeat6sKWAuiDnrUZf_YUgTZjPPlDvY",
	editions       = {0 = {id = "supporter", title = "Supporter"}},
}
