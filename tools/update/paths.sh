# Sourced by the tools here. Godot resolves a bare relative path against the
# PROJECT, not against the directory the command was typed in — so a path a
# person gives on the command line is made absolute before Godot ever sees it,
# and in the form Godot wants on Windows (C:/…, not /c/…).
absolute_path() {
	local given="$1" full
	case "$given" in
		/*|[A-Za-z]:*) full="$given" ;;
		*) full="$PWD/$given" ;;
	esac
	if command -v cygpath >/dev/null 2>&1; then
		cygpath -m "$full"
	else
		printf '%s\n' "$full"
	fi
}
