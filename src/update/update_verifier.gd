class_name UpdateVerifier
extends Object
## The two questions the updater asks before it believes anything: "did the
## author sign this" and "is this file the one that was signed for".
##
## Everything here is the engine's own `Crypto` and `HashingContext`. An RSA
## signature over a SHA-256 digest, and a SHA-256 of the pack named inside the
## signed manifest — so one signature covers the whole release without the
## signing key ever having to read sixty megabytes.

## How much of a file is hashed at a time. A megabyte keeps the memory flat
## whatever the pack grows to.
const CHUNK := 1 << 20
## A base64 RSA-4096 signature is 684 characters. Anything much longer is not
## one, and decoding it is work nobody asked for.
const MAX_SIGNATURE_TEXT := 2048


static func digest(data: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	if not data.is_empty():
		ctx.update(data)
	return ctx.finish()


## Was `data` signed by the holder of `key`'s private half?
static func signed_by(data: PackedByteArray, signature: PackedByteArray, key: CryptoKey) -> bool:
	if key == null or data.is_empty() or signature.is_empty():
		return false
	return Crypto.new().verify(HashingContext.HASH_SHA256, digest(data), signature, key)


## The release tool's half of `signed_by`. `key` must hold the private half.
static func sign(data: PackedByteArray, key: CryptoKey) -> PackedByteArray:
	return Crypto.new().sign(HashingContext.HASH_SHA256, digest(data), key)


## SHA-256 of a file as lower-case hex, or "" when it cannot be read.
static func file_sha256(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var left := file.get_length()
	while left > 0:
		var chunk := file.get_buffer(mini(CHUNK, left))
		if chunk.is_empty():
			return "" # the file shrank under us; whatever this is, it is not it
		ctx.update(chunk)
		left -= chunk.size()
	return ctx.finish().hex_encode()


## A detached signature as it is published: base64, possibly wrapped.
static func signature_from_text(text: String) -> PackedByteArray:
	var compact := text.strip_edges().replace("\n", "").replace("\r", "").replace(" ", "")
	if compact == "" or compact.length() > MAX_SIGNATURE_TEXT:
		return PackedByteArray()
	# Checked by hand first: the decoder reports garbage as an engine error, and
	# this text came off the network before anything vouched for it.
	for i in compact.length():
		var c := compact.unicode_at(i)
		var ok := (c >= 65 and c <= 90) or (c >= 97 and c <= 122) \
				or (c >= 48 and c <= 57) or c == 43 or c == 47 or c == 61
		if not ok:
			return PackedByteArray()
	return Marshalls.base64_to_raw(compact)


static func signature_to_text(signature: PackedByteArray) -> String:
	return Marshalls.raw_to_base64(signature)


## A key out of PEM text, or null. `public_only` is what the game always passes:
## it has no business holding anything else.
static func key_from_pem(pem: String, public_only: bool = true) -> CryptoKey:
	if pem.strip_edges() == "":
		return null
	var key := CryptoKey.new()
	if key.load_from_string(pem, public_only) != OK:
		return null
	return key
