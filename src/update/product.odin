// What plume is to the toolkit's update package (gt:update, docs/updates.md): its name in the manifests and the
// release's file names, what its signatures cover, and the public half of its update key (plumetool update keygen;
// the private half is in secrets/production.yaml and the release workflow's secret UPDATE_SIGNING_KEY).
package plume_update

import update "gt:update"

PRODUCT :: update.Product{
	name         = "plume",
	sign_context = "plume-update-v1\n",
	public_key   = "6KFjdY-d0PrkD3CYmEmg2-FjQv1IoyQGJpVKSQbzUeE",
}
