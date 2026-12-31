# For scripts that start a minimal image. Source it after env.sh, do not run it.
#
# A minimal image cannot read environment variables (it has no OSEnvironment) and its `st`
# takes one file, so settings travel inside a generated script: it puts them in the global
# L2PSettings, a Dictionary of strings, and then evaluates the real script.
#
#   run_with_settings IMAGE "OPTIONS OF ST" SCRIPT.st NAME=VALUE ...

run_with_settings() {
	settings_image=$1
	settings_options=$2
	settings_script=$3
	shift 3
	mkdir -p "$ROOT/build/tmp"
	settings_file=$(mktemp "$ROOT/build/tmp/settings.XXXXXX")
	# `st` wants a name that ends in .st.
	mv "$settings_file" "$settings_file.st"
	settings_file=$settings_file.st
	{
		echo "Smalltalk at: #L2PSettings put: Dictionary new."
		for pair in "$@"; do
			case $pair in *'!'*) echo "a setting must not contain '!': $pair" >&2; rm -f "$settings_file"; return 2 ;; esac
			printf "(Smalltalk at: #L2PSettings) at: '%s' put: '%s'.\n" "${pair%%=*}" "$(printf %s "${pair#*=}" | sed "s/'/''/g")"
		done
		echo "!"
		printf "'%s' asFileReference fileIn.\n" "$(printf %s "$settings_script" | sed "s/'/''/g")"
		echo "!"
	} > "$settings_file"
	settings_status=0
	# shellcheck disable=SC2086
	"$PHARO_VM" --headless "$settings_image" --no-default-preferences st $settings_options "$settings_file" || settings_status=$?
	rm -f "$settings_file"
	return $settings_status
}
