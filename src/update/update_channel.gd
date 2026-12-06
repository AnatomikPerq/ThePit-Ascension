class_name UpdateChannel
extends Resource
## Where this build looks for a newer one, and whose word it takes for it.
##
## One instance, `data/update/channel.tres`. A fork that ships its own builds
## changes that file and nothing else: the address it asks, and the public half
## of the key its releases are signed with.
##
## The key is the whole of the trust. A game that downloads its own replacement
## is a way to run code on every player's machine, and the only thing standing
## between "the author published a build" and "somebody who can answer for that
## address published one" is that the manifest is signed and this is the key it
## must verify against. So the key ships INSIDE the build, and a channel with no
## key is not a channel that trusts everybody — it is a channel that is off.

## The manifest of the newest published build. HTTPS, always.
@export var manifest_url: String = ""
## The detached signature over the manifest's exact bytes. Empty means "the
## manifest's address with `.sig` on the end", which is what the release script
## publishes.
@export var signature_url: String = ""
## Where a build's files are published, for the tool that writes the manifest.
## `{version}` is replaced. The game itself never reads it: it takes each
## pack's address from the signed manifest.
@export var download_base: String = ""
## The PEM public key releases are verified against. Written here by
## `tools/update/make_keys.sh`; the private half never enters the repository.
@export_multiline var public_key: String = ""
## Accept plain http to this machine. It exists for the probe, which serves a
## release off a loopback socket, and must never be true in the shipped file.
@export var allow_local_http: bool = false


## A channel with no address or no key is switched off, not wide open.
func configured() -> bool:
	return manifest_url != "" and public_key.strip_edges() != ""


func signature_location() -> String:
	return signature_url if signature_url != "" else manifest_url + ".sig"


## The key to verify against, or null when the PEM does not parse.
func key() -> CryptoKey:
	return UpdateVerifier.key_from_pem(public_key)


## May the game fetch this address at all?
##
## The manifest is signed, so an address inside it is the signer's word and not
## a stranger's. This is still checked, for two reasons: the manifest's own
## address is not signed by anything, and "the signer would never" is a
## sentence that stops being true the day a key leaks.
func allows(url: String) -> bool:
	var secure := url.begins_with("https://")
	var plain := url.begins_with("http://")
	if not secure and not plain:
		return false
	var rest := url.substr(8 if secure else 7)
	var authority := rest.get_slice("/", 0)
	# `http://127.0.0.1:80@elsewhere/` starts with a loopback address and goes
	# somewhere else entirely. Nothing we publish needs credentials in a URL.
	if authority == "" or authority.contains("@"):
		return false
	if secure:
		return true
	var host := authority.get_slice(":", 0)
	return allow_local_http and (host == "127.0.0.1" or host == "localhost")
