#!/usr/bin/env bash
# KRACK installer: dictionary check, executable permission and lowercase launcher.
set -Eeuo pipefail

say()  { printf '[+] %s\n' "$*"; }
warn() { printf '[!] %s\n' "$*" >&2; }
die()  { printf '[-] %s\n' "$*" >&2; exit 1; }

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd -P)"
TARGET_SCRIPT="$SCRIPT_DIR/KRACK.sh"
[[ -f "$TARGET_SCRIPT" ]] || die "KRACK.sh must be beside this installer."

has_word_files() {
    local dir="$1" file
    [[ -d "$dir" ]] || return 1
    # Glob expansion follows directory symlinks, matching KRACK's lookup.
    for file in "$dir"/*_words.txt; do
        [[ -f "$file" ]] && return 0
    done
    return 1
}

# Extract a recognised archive only when present. -n protects existing files.
ZIP_PATH=''
for candidate in \
    "$SCRIPT_DIR/KRACK_DICTIONARY.zip" \
    "$SCRIPT_DIR/krack_dictionary.zip" \
    "$SCRIPT_DIR/all_merged.zip" \
    "$SCRIPT_DIR/ALL_MERGED.zip"; do
    if [[ -f "$candidate" ]]; then ZIP_PATH="$candidate"; break; fi
done

if [[ -n "$ZIP_PATH" ]]; then
    command -v unzip >/dev/null 2>&1 || die "unzip is required. Install it with: sudo apt install unzip"
    say "Extracting: $ZIP_PATH"
    unzip -q -n "$ZIP_PATH" -d "$SCRIPT_DIR" || die "Dictionary extraction failed."
else
    say "No dictionary ZIP found; checking extracted files."
fi

# KRACK searches these directories directly, in this order.
DICT_FOUND=0
for dir in \
    "$SCRIPT_DIR/KRACK_DICTIONARY" \
    "$SCRIPT_DIR/wordlists" \
    "$SCRIPT_DIR/wordlist" \
    "$SCRIPT_DIR/all" \
    "$SCRIPT_DIR"; do
    if has_word_files "$dir"; then
        say "Language files found in: $dir"
        DICT_FOUND=1
        break
    fi
done

# Support ZIPs that contain an extra wrapper directory. Create the supported
# wordlists/ link only if that path is not already occupied.
if (( ! DICT_FOUND )); then
    nested_file="$(find -L "$SCRIPT_DIR" -mindepth 2 -maxdepth 4 -type f -name '*_words.txt' -print -quit 2>/dev/null || true)"
    if [[ -n "$nested_file" ]]; then
        nested_dir="$(dirname -- "$nested_file")"
        if [[ ! -e "$SCRIPT_DIR/wordlists" && ! -L "$SCRIPT_DIR/wordlists" ]]; then
            ln -s -- "$nested_dir" "$SCRIPT_DIR/wordlists"
            say "Created wordlists/ link to $nested_dir"
            DICT_FOUND=1
        elif has_word_files "$SCRIPT_DIR/wordlists"; then
            DICT_FOUND=1
        else
            warn "Nested dictionary found, but wordlists/ already exists and is not a usable wordlist directory."
        fi
    fi
fi

if (( ! DICT_FOUND )); then
    warn "No *_words.txt files were found. KRACK can still be installed, but language-source menus will need a recognised dictionary folder."
fi

chmod +x -- "$TARGET_SCRIPT"
[[ -x "$TARGET_SCRIPT" ]] || die "Could not add execute permission to KRACK.sh."
say "Executable permission added to KRACK.sh."

# Use a launcher rather than a symlink, so KRACK resolves SCRIPT_DIR correctly.
BIN_DIR="$HOME/.local/bin"
mkdir -p -- "$BIN_DIR"
LAUNCHER="$BIN_DIR/krack"
TMP_LAUNCHER="$(mktemp "$BIN_DIR/.krack.XXXXXX")"
{
    printf '#!/usr/bin/env bash\nexec '
    printf '%q' "$TARGET_SCRIPT"
    printf ' "$@"\n'
} > "$TMP_LAUNCHER"
chmod 755 -- "$TMP_LAUNCHER"
mv -f -- "$TMP_LAUNCHER" "$LAUNCHER"
say "Installed lowercase command: $LAUNCHER"

add_path_line() {
    local rc_file="$1"
    [[ -e "$rc_file" ]] || : > "$rc_file"
    if ! grep -Fq '# KRACK PATH setup' "$rc_file"; then
        printf '\n# KRACK PATH setup\nexport PATH="$HOME/.local/bin:$PATH"\n' >> "$rc_file"
        say "Added ~/.local/bin to $(basename -- "$rc_file")."
    fi
}
add_path_line "$HOME/.zshrc"
add_path_line "$HOME/.bashrc"
add_path_line "$HOME/.profile"

missing=()
for dep in python3 awk numfmt mktemp shuf; do
    command -v "$dep" >/dev/null 2>&1 || missing+=("$dep")
done
if ((${#missing[@]})); then
    warn "Missing runtime commands: ${missing[*]}"
else
    say "Required runtime commands are present."
fi

case ":$PATH:" in
    *":$BIN_DIR:"*) say "Try: krack --help" ;;
    *) say "Reload your shell with: source ~/.zshrc (or open a new terminal)." ;;
esac
say "Installation finished."
