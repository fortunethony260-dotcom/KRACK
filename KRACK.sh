#!/usr/bin/env bash
# krack.sh — streaming wordlist generator with direct tool piping
# Modes: 1) default word + wordlist  2) alphanumeric combination
#        3) pattern match  4) password profiler  5) pipe into tool
#        6) strong password  7) donation  8) exit
set -euo pipefail
export LC_ALL=C

# Where the script itself lives, so the per-language wordlist files can be
# found sitting right beside it (see find_wordlist_dir below).
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]:-$0}")" >/dev/null 2>&1 && pwd -P)

WORKDIR=$(mktemp -d) || { printf '[-] mktemp failed\n' >&2; exit 1; }
trap 'rm -rf -- "$WORKDIR"' EXIT INT TERM

BATCHSIZE=${BATCHSIZE:-1000}
HYDRA_BATCH=${HYDRA_BATCH:-40000000}
CASE_MAX=${CASE_MAX:-64}
# Must be exported: streammix/streampattern/streamprofiler read this via
# os.environ in their python subprocess. Without "export" it never reached
# them, so every one of those subprocesses silently used their own internal
# fallback of 12 regardless of this value — which is exactly why any
# base+word combo longer than 12 letters (i.e. almost anything past the very
# first/shortest word) fell back to just a handful of case forms instead of
# the full 2^n mix.
export CASE_MAX
DICTFILE=${DICTFILE:-/usr/share/dict/words}

# Safety cap applied ONLY to words pulled from a dictionary source
# (/usr/share/dict/words, the python word-list fallback, or the built-in
# embedded wordlist) — never to your own MIXBASE or a wordlist file you
# point the script at directly, which stay entirely your call, same as
# Mode 2's own length warning. This exists because CASE_MAX=64 is applied
# per word: a real dictionary can contain words 25-28+ letters long (e.g.
# "antidisestablishmentarianism"), and at CASE_MAX=64 a single word that
# long triggers 2^28+ case-permutation attempts, which will hang the run.
# Capping dictionary-sourced words at MAXWORDLEN keeps CASE_MAX=64 exactly
# as set while removing the one path that silently handed you a word long
# enough to blow that up. Set MAXWORDLEN=0 to disable this cap entirely.
MAXWORDLEN=${MAXWORDLEN:-20}

# Resolves MAXWORDLEN=0 (cap disabled) into an effectively-unbounded value
# so the same awk filter expression works whether the cap is on or off.
effective_maxwordlen() {
    local m=$MAXWORDLEN
    (( m > 0 )) || m=999999
    printf '%s' "$m"
}

ALNUM='abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'
SPECIALS='@#£&-+()/":;'
SPECIALS+="'"
SPECIALS+='!? ~`|•√÷×§∆€¥$¢^°={}\%©®™✓[]'

RED='\033[31m'
GRN='\033[32m'
YEL='\033[33m'
BLU='\033[34m'
MAG='\033[35m'
CYN='\033[36m'
WHT='\033[37m'
BOLD='\033[1m'
RESET='\033[0m'

# ─────────────────────────────────────────────────────────────
# Clean terminal banner frame for the subtitle under the fixed KRACK logo.
# ─────────────────────────────────────────────────────────────
dotted_banner() {
    local color=$1 plain=$2 colored=${3:-$2}
    local width=$(( ${#plain} + 4 ))
    (( width < 24 )) && width=24
    local dots pad lpad rpad lspace rspace
    printf -v dots '%*s' "$width" ''
    dots=${dots// /·}
    pad=$(( width - ${#plain} - 2 ))
    (( pad < 0 )) && pad=0
    lpad=$(( pad / 2 ))
    rpad=$(( pad - lpad ))
    printf -v lspace '%*s' "$lpad" ''
    printf -v rspace '%*s' "$rpad" ''
    printf '%b' "${color}${BOLD}"
    printf '┌%s┐\n' "$dots"
    printf '%b' "$RESET"
    printf '%b' "${color}${BOLD}│${RESET}"
    printf ' %s%s%s ' "$lspace" "$colored" "$rspace"
    printf '%b\n' "${color}${BOLD}│${RESET}"
    printf '%b' "${color}${BOLD}"
    printf '└%s┘' "$dots"
    printf '%b\n' "$RESET"
}

# ─────────────────────────────────────────────────────────────
# Fifteen rotating wordlist/password-themed terminal banners.
# The original KRACK skull-and-wordmark remains the permanent logo.
# ─────────────────────────────────────────────────────────────
banner_broken_padlock() {
    cat <<'ART'
               .......
            :::       :::
           :::         :::
          :::           :::
          :::
          :::
      ::::::::::::::::::::::::
      ::::                ::::
      ::::  ACCESS        ::::
      ::::       \\       ::::
      ::::       GRANTED  ::::
      ::::                ::::
      ::::                ::::
      ::::::::::::::::::::::::

ART
}

banner_antique_key() {
    cat <<'ART'
     MMMMMM
    MM    MM                     MMMMMMMMM
   MM  MM   MM           MMMMMM  MMM   MMM
   MM M  M  MMMMMMMMMMMMMMMMMMMM MM     MM
   MM  MM   MM           MMMMMM  MMM   MMM
    MM    MM             MM  MM  MMMM MMMM
     MMMMMM              M    M  MMMM MMMM
                                 MMMMMMMMM

                       M A S T E R   K E Y
ART
}

banner_poison_bottle() {
    cat <<'ART'
           MMMMMMMMMMMMMMM
         MMMMMMMMMMMMMMMMMMM
       ::::::::::::::::::::::::
        MMMM              MMMM
         MMM              MMM
        MMMM|            |MMMM
       MMMMM\            /MMMMM
      MMMMMMM|          |MMMMMMM
    MMMM/       ______       \MMMM
   MMMM|     .-'      '-.     |MMMM
   MMMM|    /            \    |MMMM
   MMMM|   |,  .-.  .-.  ,|   |MMMM
   MMMM|   | )(_o/  \o_)( |   |MMMM
   MMMM|   |/     /\     \|   |MMMM
   MMMM|   (_     ^^     _)   |MMMM
   MMMM|    \__|IIIIII|__/    |MMMM
   MMMM|     | \IIIIII/ |     |MMMM
   MMMM|     \          /     |MMMM
   MMMM|      `--------`      |MMMM
   MMMM|                      |MMMM
   MMMM|        POISION       |MMMM
   MMMM^^^^^^^^^^^^^^^^^^^^^^^^MMMM
    MMMMMMMMMMMMMMMMMMMMMMMMMMMMMM
      MMMMMMMMMMMMMMMMMMMMMMMMM
        MMMMMMMMMMMMMMMMMMMMM
ART
}

banner_krack_type() {
    cat <<'ART'
     ██╗  ██╗██████╗  █████╗  ██████╗██╗  ██╗
     ██║ ██╔╝██╔══██╗██╔══██╗██╔════╝██║ ██╔╝
     █████╔╝ ██████╔╝███████║██║     █████╔╝
     ██╔═██╗ ██╔══██╗██╔══██║██║     ██╔═██╗
     ██║  ██╗██║  ██║██║  ██║╚██████╗██║  ██╗
     ╚═╝  ╚═╝╚═╝  ╚═╝╚═╝  ╚═╝ ╚═════╝╚═╝  ╚═╝
             // WORDS INTO SIGNAL //
ART
}

banner_open_wordbook() {
    cat <<'ART'
          .======================================.
         /  .-----------------.  .---------------. \\
        /  /  WORDLIST FIELD   \\ /   INDEX / 001   \\ \\
       |  |  -----------------  |  ----------------  | |
       |  |  alpha      [01]    |  [A]  entries      | |
       |  |  bravo      [02]    |  [B]  phrases      | |
       |  |  cipher     [03]    |  [C]  patterns     | |
       |  |  delta      [04]    |  [D]  dictionary   | |
       |  |  entropy    [05]    |  [E]  references   | |
       |  |                     |                    | |
        \\  `-----------------' \\ `----------------' /
         `-.____________________| |________________.-'
ART
}

banner_osint_tree() {
    cat <<'ART'
                           [ ROOT ]
                              |
                 .------------+------------.
                 |            |            |
              [NAMES]      [DOMAINS]    [PUBLIC]
                 |            |            |
             .---+---.    .---+---.    .---+---.
             |       |    |       |    |       |
          [ALIASES][LINKS][DNS] [SITES][DOCS][RECORDS]
             \\       |    |       |    |       /
              `-------+----+-------+----+------'
                              |
                       [ SOURCE MAP ]
                         O S I N T
ART
}

banner_dictionary_stack() {
    cat <<'ART'
             __________________________
            /_________________________/|
           |  THE WORDLIST ARCHIVE    | |
           |-------------------------| |
           |  VOL. 01  /  A - F      | |
           |  VOL. 02  /  G - M      | |
           |  VOL. 03  /  N - S      | |
           |  VOL. 04  /  T - Z      | /
           |_________________________|/
                 ||           ||
          _______||___________||_______
         /____________________________/|
        |  DICTIONARY  //  INDEX       | |
        |_____________________________|/
ART
}

banner_password_vault() {
    cat <<'ART'
    ╔══════════════════════════════════════════════════════════════╗
    ║  ██████╗ ███████╗███████╗████████╗███████╗██████╗  ██████╗   ║
    ║  ██╔══██╗██╔════╝██╔════╝╚══██╔══╝██╔════╝██╔══██╗██╔═══██╗  ║
    ║  ██████╔╝█████╗  ███████╗   ██║   █████╗  ██████╔╝██║   ██║  ║
    ║  ██╔══██╗██╔══╝  ╚════██║   ██║   ██╔══╝  ██╔══██╗██║   ██║  ║
    ║  ██║  ██║███████╗███████║   ██║   ███████╗██║  ██║╚██████╔╝  ║
    ║  ╚═╝  ╚═╝╚══════╝╚══════╝   ╚═╝   ╚══════╝╚═╝  ╚═╝ ╚═════╝   ║
    ║                                                              ║
    ║    ███████╗███████╗████████╗██╗   ██╗██████╗ ███████╗        ║
    ║    ██╔════╝██╔════╝╚══██╔══╝██║   ██║██╔══██╗██╔════╝        ║
    ║    ███████╗█████╗     ██║   ██║   ██║██████╔╝█████╗          ║
    ║    ╚════██║██╔══╝     ██║   ██║   ██║██╔══██╗██╔══╝          ║
    ║    ███████║███████╗   ██║   ╚██████╔╝██║  ██║███████╗        ║
    ║    ╚══════╝╚══════╝   ╚═╝    ╚═════╝ ╚═╝  ╚═╝╚══════╝        ║
    ║                                                              ║
    ║    ┌──────────────────────────────────────────────────────┐  ║
    ║    │  ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓   │  ║
    ║    │  ▓  ▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄ ▓   │  ║
    ║    │  ▓  ██████████████████████████████████████████   ▓   │  ║
    ║    │  ▓  █  █  VAULT STATUS: SEALED  ██ █ █  █  █  █  ▓   │  ║
    ║    │  ▓  █  █  ██████████████████████████████████████ ▓   │  ║
    ║    │  ▓  █▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀ ▓   │  ║
    ║    │  ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓   │  ║
    ║    └──────────────────────────────────────────────────────┘  ║
    ║                                                              ║
    ║    [AES-256]  [ADMIN124]  [ZERO-KNOWLEDGE]  [AIR-GAPPED]     ║
    ╚══════════════════════════════════════════════════════════════╝

ART
}

banner_fingerprint() {
    cat <<'ART'
                                      #########
                                  #######     #####
                                #####             ####
                               ####                  ###
                              ####                    ####
                             ###        ########        ###
                            ###       ############       ###
                           ####     ######    ######      ###
                      #    ###     ####          ####     ####
                     #    ###     ###              ###     ###
                    ##    ###    ###                ###     ###
                   ###    ###    ###     @@@@@#      ###    ###
                   ##     ##    ###     @@@@@@@#     ###     ##
                   ##    ###    ###    @@@   @@@#     ###    ###
                   ##    ###    ###    @@      @##    ###    ###
                   ##    ###    ###    @@       @#    ###    ###
                 ##    ###    ###    @@@   @    @##    ##    ###
                 ##     ##    ###    @@@@@@@    @##    ##    ###
                 ###    ##     ##     @@@@@@    ###    ##    ###
                 ###    ###    ###      @@      ##    ###    ###
                 ###    ###     ###            ###    ###    ###
                  ##     ###    ####          ###     ###    ###
                  ###    ###     #####      #####    ###     ##
                  ###     ###      ############      ###    ###
                   ###     ###       #########      ###     ##
                   ###     ####                    ###     ###
                    ###     ####                  ###      ###
                     ###      ####              ####      ###
                      ###      ######        ######      ###
                      ####       ################       ###
                        ###        ############        ###
                         ####                        ####
                            ##                      ####
                               ##                #####
                                              ##

                              F I N G E R P R I N T
ART
}

banner_wordlist_terminal() {
    cat <<'ART'
      .==================================================.
      | KRACK // WORDLIST CONSOLE                         |
      |--------------------------------------------------|
      | $ index --source dictionary                      |
      | [001]  alpha                                     |
      | [002]  bravo                                     |
      | [003]  cipher                                    |
      | [004]  password123                               |
      | [005]  entropy                                   |
      |--------------------------------------------------|
      | STATUS: READY                 FORMAT: PLAIN TEXT |
      '=================================================='
ART
}

banner_cipher_grid() {
    cat <<'ART'
       .----------------------------------------------.
       |  01 10 11 00  |  10 01 00 11  |  11 00 10 01  |
       |---------------+---------------+---------------|
       |  A7 3C 9F 02  |  D1 8B 44 E0  |  6A 2D 71 C9  |
       |---------------+---------------+---------------|
       |  00110101     |  11001010     |  01011100     |
       |---------------+---------------+---------------|
       |       C I P H E R   /   H A S H   M A P       |
       '----------------------------------------------'
ART
}

banner_keyhole() {
    cat <<'ART'
╔══════════════════════════════════════════════════════════════════════════╗
║                 ◈  KRACK  /  KEYHOLE  /  ACCESS CORE  ◈                  ║
╟──────────────────────────────────────────────────────────────────────────╢
║                                                                          ║
║              ╭────────────────────────────────────────────╮              ║
║              │░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░│              ║
║              │▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒│              ║
║              │▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓│              ║
║              │▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓          ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓│              ║
║              │▓▓▓▓▓▓▓▓▓▓▓▓▓▓                ▓▓▓▓▓▓▓▓▓▓▓▓▓▓│              ║
║              │▓▓▓▓▓▓▓▓▓▓▓▓                    ▓▓▓▓▓▓▓▓▓▓▓▓│              ║
║              │▓▓▓▓▓▓▓▓▓▓▓                      ▓▓▓▓▓▓▓▓▓▓▓│              ║
║              │▓▓▓▓▓▓▓▓▓▓▓                      ▓▓▓▓▓▓▓▓▓▓▓│              ║
║              │▓▓▓▓▓▓▓▓▓▓▓▓                    ▓▓▓▓▓▓▓▓▓▓▓▓│              ║
║              │▓▓▓▓▓▓▓▓▓▓▓▓▓▓                ▓▓▓▓▓▓▓▓▓▓▓▓▓▓│              ║
║              │▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓          ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓│              ║
║              │▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓      ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓│              ║
║              │▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓      ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓│              ║
║              │▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓      ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓│              ║
║              │▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓      ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓│              ║
║              │▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒      ▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒│              ║
║              │▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒    ▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒│              ║
║              │▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒  ▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒│              ║
║              ╰────────────────────────────────────────────╯              ║
║                                                                          ║
╟──────────────────────────────────────────────────────────────────────────╢
║         ⌁  KEYWAY PROFILE  //  CUTOUT: 01  //  STATE: SEALED  ⌁          ║
║          [ ACCESS CONTROL ]    ━━━━━━━━━━━    [ paSsWoRd123@ ]           ║
╚══════════════════════════════════════════════════════════════════════════╝
                         KEYHOLE
ART
}

banner_passphrase_scroll() {
    cat <<'ART'
             .~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~.
          :::                                :::
         ::   .----------------------------.   ::
         /   /  PASS PHRASE / FIELD NOTE    \   \
        |    | --------------------------   |    |
        |    | four words make a phrase     |    |
        |    | length matters               |    |
        |    | symbols add variation        |    |
        |    | keep the record readable     |    |
         \   \\  ________________________  //   /
        ::    "----------------------------"   ::
         :::                                :::
           "~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~"
ART
}

banner_index_cards() {
    cat <<'ART'
        .--------------------.      .--------------------.
        |  WORD INDEX / A-F  |      |  WORD INDEX / G-M  |
        |--------------------|      |--------------------|
        |  A  admin          |      |  G  gamma          |
        |  B  broken         |      |  H  hash           |
        |  C  cipher         |      |  I  index          |
        |  D  decipher       |      |  K  krack          |
        |  E  encrypt        |      |  L  lookup         |
        '--------------------'      '--------------------'
             ||  ||                      ||  ||
        .--------------------.      .--------------------.
        |  WORD INDEX / N-Z  |      |  SOURCE / NOTES    |
        |--------------------|      |--------------------|
        |  N  nonce          |      |  FILE: words.txt   |
        |  P  phrase         |      |  TYPE: plain text  |
        |  S  salt           |      |  STATE: indexed    |
        '--------------------'      '--------------------'
ART
}

banner_hash_chain() {
    cat <<'ART'
       .------------------------------------------------.
       |   .--------.      .--------.      .--------.   |
       |  /  HASH  /|---->|  HASH  /|---->|  HASH  /|   |
       | '--------' |     '--------' |     '--------' | |
       | |  9F2A  | |     |  31BC  | |     |  A880  | | |
       | |________|/      |________|/      |________|/  |
       |                                                |
       |   INPUT  --->  DIGEST  --->  CHECK             |
       '------------------------------------------------'
ART
}

random_password_banner() {
    local -a banners=(
        banner_broken_padlock banner_antique_key banner_poison_bottle
        banner_krack_type banner_open_wordbook banner_osint_tree
        banner_dictionary_stack banner_password_vault banner_fingerprint
        banner_wordlist_terminal banner_cipher_grid banner_keyhole
        banner_passphrase_scroll banner_index_cards banner_hash_chain
    )
    local -a palette=("$GRN" "$CYN" "$MAG" "$BLU" "$WHT" "$YEL")
    local selected=${banners[$(( RANDOM % ${#banners[@]} ))]}
    local color=${palette[$(( RANDOM % ${#palette[@]} ))]}
    printf '\n%b' "${color}${BOLD}"
    "$selected"
    printf '%b\n' "$RESET"
}

printheader() {
    printf "${RED}${BOLD}"
    cat <<'HDR'
                ______
             .-'      '-.
            /            \
           |,  .-.  .-.  ,|
           | )(_o/  \o_)( |
           |/     /\     \|
           (_     ^^     _)
            \__|IIIIII|__/
             | \IIIIII/ |
             \          /
              `--------`
 ██╗  ██╗██████╗ ██╗  ██╗ ██████╗██╗  ██╗
 ██║ ██╔╝██╔══██╗██║  ██║██╔════╝██║ ██╔╝
 █████╔╝ ██████╔╝███████║██║     █████╔╝
 ██╔═██╗ ██╔══██╗╚════██║██║     ██╔═██╗
 ██║  ██╗██║  ██║     ██║╚██████╗██║  ██╗
 ╚═╝  ╚═╝╚═╝  ╚═╝     ╚═╝ ╚═════╝╚═╝  ╚═╝
HDR
    printf "${RESET}"
    dotted_banner "$RED" "KR4CK — Wordlist & Password Toolkit"
    random_password_banner
    printf "  Disclaimer: This tool is provided for educational and authorized\n"
    printf "  security testing only. What you do with the output is solely your\n"
    printf "  responsibility. Use it ethically and within the law.\n\n"
}

# ─────────────────────────────────────────────────────────────
# Original phrase-specific mini icons and original catchphrases.
# Only the phrase presentation below has been redesigned.
# ─────────────────────────────────────────────────────────────

# Real ESC-byte versions used by the original keyword highlighter.
_esc() { printf '%b' "$1"; }
E_RED=$(_esc "$RED"); E_BOLD=$(_esc "$BOLD"); E_RESET=$(_esc "$RESET")

QUOTE_KEYWORDS=(password passwords admin credential credentials trying
                breach leaked leak hash hashing hashcat salt dictionary
                entropy mfa lockout rainbow stuffing reuse leet root toor
                guest botnet qwerty)
art_broken_lock() {
    cat <<'ART'
               .......
            :::       :::
           :::         :::
          :::           :::          <=|
          :::                        <=|
          :::         |^^^^^|        <=|
      ::::::::::::::::::::::::
      ::::                ::::
      ::::                ::::
      ::::     KRACKED    ::::
      ::::                ::::
      ::::                ::::
      ::::                ::::
      ::::::::::::::::::::::::

ART
}

art_skull() {
    cat <<'ART'
   /\_/\
  ( o.o )
   > ^ <
ART
}

art_keyhash() {
    cat <<'ART'
     MMMMMM
    MM    MM
   MM  MM   MM           MMMMMM
   MM M  M  MMMMMMMMMMMMMMMMMMMM
   MM  MM   MM           MMMMMM
    MM    MM             MM  MM
     MMMMMM              M    M

ART
}

art_warn() {
    cat <<'ART'
                   ^
                  / \
                 /   \
                /     \
               /       \
              /         \
             / ::::::::: \
            /   :::::::   \
           /     :::::     \
          /       :::       \
         /         :         \
        /                     \
       /          :::          \
      /          :::::          \
     /            :::            \
    /                             \
   /_______________________________\

ART
}


quote_lines() {
    cat <<'QUOTES_EOF'
broken|Trying user: admin, pass: admin... still works till date.
none|Generating 10 million variations of "Password123!" because nobody learns.
none|Default credentials: the VIP pass nobody asked for.
none|Rule #1 of password security: don't write it on a sticky note under the keyboard.
none|Rule #2 of password security: don't use "Password123!" as the sticky note decoy.
none|Your password isn't complex-it's just "Summer2024" with a "!" at the end.
none|Mutating "admin" into "4dm1n_2025!" and calling it a day.
broken|Brute-forcing the login form while the admin still has SSH open with root:toor.
none|A 12-character dictionary word is just a speed bump with a friendly wave.
none|Entropy called-it wants your pet's name and birth year back.
skull|Credential stuffing: turning one leaked database into everyone else's problem.
none|Why use MFA when "123456" has worked for fifteen years?
none|Password policy says 14 chars + symbol + number -> "Welcome123456!" enters the chat.
none|Wordlists don't guess-they just remember what humans always pick.
keyhash|Hashing passwords without salt is like locking the door and leaving the key in the deadbolt.
none|Rainbow tables: precomputed shortcuts for people who skipped the basics.
none|Found default creds: guest / guest. Access granted, dignity lost.
skull|Your "unbreakable" password is line #412 in a public leak.
none|Combining words, numbers, and leet-speak: classic human predictability on autopilot.
skull|Password reuse: one breach to rule them all.
warn|Lockout policy triggered after 5 tries-time to grab coffee or rotate IPs.
none|Nothing says "enterprise security" like "Admin@123" on a production portal.
none|Dictionary attack: proving the dictionary is bigger than your imagination.
none|Short passwords age like milk; long passphrases age like... slightly better milk.
none|hashcat finished in 4 seconds. The password was "password1".
none|"qwerty" has been in every breach since breaches were invented.
none|Two-factor auth: the one thing standing between "admin" and the server room.
skull|if you "Password" is guessed with this tool within 2 months, it was weak!.
none|A strong password is a sentence. A weak one is a Post-it note.
keyhash|Salting your hashes: because plain MD5 never forgave anyone.
broken|root:root - the password that launched a thousand botnets.
QUOTES_EOF
}


highlight_quote() {
    local text=$1 basecolor=$2
    local kw out="$text"
    local e_basecolor
    e_basecolor=$(_esc "$basecolor")
    for kw in "${QUOTE_KEYWORDS[@]}"; do
        out=$(printf '%s' "$out" | sed -E "s/\<(${kw})\>/${E_RESET}${E_BOLD}${E_RED}\1${E_RESET}${e_basecolor}/Ig")
    done
    printf "${basecolor}%s${RESET}" "$out"
}


print_phrase_card() {
    local phrase=$1 color=$2
    local border line colored pad
    local -a lines=()

    mapfile -t lines < <(printf '%s\n' "$phrase" | fold -s -w 68)
    (( ${#lines[@]} )) || lines=("$phrase")
    printf -v border '%*s' 72 ''
    border=${border// /═}

    printf '%b' "${color}${BOLD}"
    printf '  ╭%s╮\n' "$border"
    printf '%b' "$RESET"
    for line in "${lines[@]}"; do
        colored=$(highlight_quote "$line" "$color")
        pad=$(( 68 - ${#line} ))
        (( pad < 0 )) && pad=0
        printf '  %b│%b  %s%*s  %b│%b\n' "$color" "$RESET" "$colored" "$pad" '' "$color" "$RESET"
    done
    printf '%b' "${color}${BOLD}"
    printf '  ╰%s╯\n' "$border"
    printf '%b' "$RESET"
}

render_catchphrase() {
    local phrase=$1 color=$2
    local font rendered='' line
    local -a fonts=(standard small slant)

    # FIGlet is an optional accent; the complete original phrase is always
    # printed below it and is never shortened or rewritten.
    if command -v figlet >/dev/null 2>&1 && (( RANDOM % 2 == 0 )); then
        font=${fonts[$(( RANDOM % ${#fonts[@]} ))]}
        rendered=$(figlet -w 76 -f "$font" -c KRACK 2>/dev/null || true)
        if [[ -n $rendered ]]; then
            printf '%b' "${color}${BOLD}"
            while IFS= read -r line; do printf '  %s\n' "$line"; done <<< "$rendered"
            printf '%b\n' "$RESET"
        fi
    fi

    # Use boxes when present; otherwise use the built-in double-line frame.
    # Input is folded first so a long catchphrase stays inside normal terminals.
    if command -v boxes >/dev/null 2>&1 && (( RANDOM % 2 == 0 )); then
        rendered=$(printf '%s\n' "$phrase" | fold -s -w 66 | boxes 2>/dev/null || true)
        if [[ -n $rendered ]]; then
            printf '%b' "${color}${BOLD}"
            while IFS= read -r line; do printf '  %s\n' "$line"; done <<< "$rendered"
            printf '%b\n' "$RESET"
            return 0
        fi
    fi

    print_phrase_card "$phrase" "$color"
}

print_random_quote() {
    local -a qlines=()
    mapfile -t qlines < <(quote_lines)
    local n=${#qlines[@]}
    (( n > 0 )) || return 0
    local idx=$(( RANDOM % n ))
    local line=${qlines[$idx]}
    local artkey=${line%%|*}
    local phrase=${line#*|}

    local -a palette=("$GRN" "$CYN" "$MAG" "$BLU" "$WHT" "$YEL")
    local basecolor=${palette[$(( RANDOM % ${#palette[@]} ))]}

    case $artkey in
        broken)  printf '%b' "$basecolor"; art_broken_lock; printf '%b\n' "$RESET" ;;
        skull)   printf '%b' "$basecolor"; art_skull;        printf '%b\n' "$RESET" ;;
        keyhash) printf '%b' "$basecolor"; art_keyhash;       printf '%b\n' "$RESET" ;;
        warn)    printf '%b' "$basecolor"; art_warn;          printf '%b\n' "$RESET" ;;
    esac

    printf '%b\n' "${basecolor}${BOLD}  // STARTUP TRANSMISSION //${RESET}"
    render_catchphrase "$phrase" "$basecolor"
    printf '\n'
}

die()  { printf '[-] %s\n' "$1" >&2; exit 1; }
note() { printf '[+] %s\n' "$1"; }
warn() { printf '[!] %s\n' "$1" >&2; }

# ─────────────────────────────────────────────────────────────
# Box frame — identical geometry to the main menu, per-menu colour
# ─────────────────────────────────────────────────────────────
box() {
    local color=$1
    shift

    local -a box_lines=("$@") widths=()
    local width=56 i pad border

    # Measure terminal display width, not UTF-8 byte count. This keeps
    # accented letters and wide Unicode characters inside the frame.
    mapfile -t widths < <(
        printf '%s\0' "${box_lines[@]}" |
            python3 -c '
import sys, unicodedata

def display_width(value):
    total = 0
    for char in value:
        if unicodedata.combining(char) or unicodedata.category(char) in ("Mn", "Me", "Cf"):
            continue
        total += 2 if unicodedata.east_asian_width(char) in ("W", "F") else 1
    return total

items = sys.stdin.buffer.read().split(b"\0")
if items and items[-1] == b"":
    items.pop()
for item in items:
    print(display_width(item.decode("utf-8", "replace")))
'
    )

    for i in "${!box_lines[@]}"; do
        if (( widths[i] > width )); then
            width=${widths[i]}
        fi
    done

    printf -v border '%*s' "$((width + 2))" ''
    border=${border// /═}

    printf '%b' "${color}${BOLD}"
    printf '╔%s╗\n' "$border"
    printf '%b' "$RESET"

    for i in "${!box_lines[@]}"; do
        pad=$((width - widths[i]))
        printf '%b║%b' "$color" "$RESET"
        printf ' %s%*s ' "${box_lines[i]}" "$pad" ''
        printf '%b║%b\n' "$color" "$RESET"
    done

    printf '%b' "${color}${BOLD}"
    printf '╚%s╝\n' "$border"
    printf '%b' "$RESET"
}

usage() {
    printf "Usage: KRACK.sh [-m MODE] [-h]\n"

    printf " -m, --mode N   Run mode N directly (1-6)\n"
    printf '%s\n' "-h, --help     Show this help"

    printf "MODES\n"
    printf "1  Default word + wordlist\n"
    printf  "Mix one base word with a file, generated names, or the built-in\n"
    printf "dictionary (first N / random / letter range). Optional numbers,\n"
    printf "specials, leet-speak, and full upper/lower case expansion.\n"

    printf "2  Alphanumeric combination\n"
    printf "Every string over a charset (letters+digits, +specials, or custom)\n"
    printf "for a min–max length. Shows size estimate before generating.\n"

    printf "3  Pattern match\n"
    printf "Build candidates from a pattern:\n"
    printf '%s\n' "@ lower letter   , upper letter   % digit   ^ symbol"
    printf '%s\n' "- substitution (typed text, or built-in list: random / a-z range)"
    printf ". alphanumeric+specials combo (asks length, no maximum)\n"
    printf "other chars are literals\n"
    printf "Case expansion applies to letters outside each "." slot.\n"

    printf "4  Password profiler\n"
    printf "Targeted list from names, dates, pet, company, phone, and extra\n"
    printf '%s\n' "keywords. Optional symbols (append or mid-word) and case expansion."

    printf "5  Pipe into tool\n"
    printf '%s\n' "Stream Mode 1–4 output into hashcat, john, aircrack-ng, ffuf,"
    printf "gobuster, hydra, or a custom command (use PIPE as the placeholder).\n"

    printf "6  Strong password\n"
    printf '%s\n' "Random high-entropy passwords (length 4–128, optional specials)."

    printf "ENV (optional)\n"
    printf "BATCHSIZE=1000   HYDRA_BATCH=40000000   CASE_MAX=64\n"
    printf "MAXWORDLEN=20    DICTFILE=/usr/share/dict/words\n"

    printf "For authorized testing and education only.\n"

}

checkdeps() {
    local d
    for d in python3 awk numfmt mktemp shuf; do
        command -v "$d" >/dev/null 2>&1 || die "missing dependency: $d"
    done
}

needcmd() { command -v "$1" >/dev/null 2>&1 || die "tool not installed: $1"; }

ask() {
    local var=$1 prompt=$2 def=${3-} ans=''
    if [[ -n $def ]]; then
        printf '%s [%s]: ' "$prompt" "$def"
    else
        printf '%s: ' "$prompt"
    fi
    IFS= read -r ans || ans=$def
    [[ -z $ans ]] && ans=$def
    printf -v "$var" '%s' "$ans"
}

confirm() {
    local ans=''
    printf '%s [y/N]: ' "$1"
    IFS= read -r ans || ans=n
    [[ ${ans,,} == y ]]
}

humansize() {
    local b=${1:-0}
    if (( b < 1024 )); then printf '%s B\n' "$b"; return 0; fi
    numfmt --to=iec-i --suffix=B --format='%.1f' "$b" 2>/dev/null || printf '%s B\n' "$b"
}

report() {
    local f=$1
    note "done. lines: $(wc -l < "$f")  size: $(humansize "$(stat -c%s "$f")")"
}

guardoverwrite() {
    local f=$1
    if [[ -e $f ]]; then
        confirm "  '$f' exists — overwrite?" || die "aborted (output exists)"
    fi
    mkdir -p -- "$(dirname -- "$f")"
}

# ─────────────────────────────────────────────────────────────
# Module installer — private venv (only used when /usr/share/dict/words is absent)
# ─────────────────────────────────────────────────────────────
pkgname() {
    case $1 in
        english_words) printf 'english-words' ;;
        *)             printf '%s' "$1" ;;
    esac
}

ensuremods() {
    local venv_dir="${XDG_DATA_HOME:-$HOME/.local/share}/wordlist_gen/venv"
    local py="$venv_dir/bin/python"
    local pip_bin="$venv_dir/bin/pip"

    if [[ ! -x "$py" ]]; then
        python3 -m venv "$venv_dir" || die "failed to create venv (check python3-venv)"
    fi

    local m missing=()
    for m in "$@"; do
        "$py" -c "import $m" >/dev/null 2>&1 || missing+=("$m")
    done

    (( ${#missing[@]} )) || return 0

    warn "missing python modules: ${missing[*]}"
    confirm "install them now via pip into venv?" || die "cannot continue without: ${missing[*]}"

    local pkgs=()
    for m in "${missing[@]}"; do
        pkgs+=("$(pkgname "$m")")
    done

    "$pip_bin" install --quiet --upgrade "${pkgs[@]}" || die "pip install failed"

    for m in "${missing[@]}"; do
        "$py" -c "import $m" >/dev/null 2>&1 || die "still missing after install: $m"
    done

    note "modules installed in venv ($venv_dir)"
}

# ─────────────────────────────────────────────────────────────
# Dictionary word source: /usr/share/dict/words first, modules as fallback.
# Any nltk chatter is thrown into /dev/null.
# ─────────────────────────────────────────────────────────────
dictsource() {
    local count=$1 out=$2
    local maxlen; maxlen=$(effective_maxwordlen)
    : > "$out"

    if [[ -r $DICTFILE ]]; then
        { awk -v maxlen="$maxlen" 'length($0) >= 2 && length($0) <= maxlen && /^[A-Za-z]+$/ { print tolower($0) }' "$DICTFILE" 2>/dev/null \
            | awk '!seen[$0]++' \
            | head -n "$count" > "$out" ; } || true
        [[ -s $out ]] && return 0
    fi

    local venv_py="${XDG_DATA_HOME:-$HOME/.local/share}/wordlist_gen/venv/bin/python"
    [[ -x $venv_py ]] || venv_py=python3

    "$venv_py" -c '
import sys, io, contextlib
n = int(sys.argv[1])
words = []
with contextlib.redirect_stderr(io.StringIO()):
    try:
        from english_words import english_words_set
        words = sorted(english_words_set)
    except Exception:
        try:
            import nltk
            from nltk.corpus import words as nw
            words = nw.words()
        except Exception:
            words = []
if not words:
    words = ["password","admin","welcome","letmein","qwerty","monkey","dragon",
             "master","login","abc123","iloveyou","princess","football","shadow",
             "sunshine","trustno1","batman","access","flower","hello","secret",
             "love","god","money","summer","winter","ninja","soccer","hunter"]
seen = set()
out = []
for w in words:
    w = w.strip().lower()
    if w and w.isalpha() and w not in seen:
        seen.add(w)
        out.append(w)
    if len(out) >= n:
        break
sys.stdout.write("\n".join(out) + "\n")
' "$count" > "$out" 2>/dev/null

    [[ -s $out ]]
}


# ─────────────────────────────────────────────────────────────
# Per-language wordlists — read directly from files on disk, one file
# per language, instead of a single English wordlist embedded in the
# script. Point SCRIPT_DIR at a folder containing the *_words.txt
# files (unzip KRACK_DICTIONARY.zip beside this script; its
# "KRACK_DICTIONARY/" folder is supported directly) and every
# mode that used the old built-in English wordlist now lets you pick
# which language's file to pull from first.
# ─────────────────────────────────────────────────────────────

find_wordlist_dir() {
    local d
    for d in \
        "$SCRIPT_DIR/KRACK_DICTIONARY" \
        "$SCRIPT_DIR/wordlists" \
        "$SCRIPT_DIR/wordlist" \
        "$SCRIPT_DIR/all" \
        "$SCRIPT_DIR"; do
        [[ -d $d ]] || continue
        if compgen -G "$d"'/*_words.txt' > /dev/null 2>&1; then
            printf '%s\n' "$d"
            return 0
        fi
    done
    return 1
}

# Populates LANG_NAMES[] (display names) and LANG_FILES[] (matching
# paths), sorted alphabetically by display name, from whatever
# *_words.txt files are actually present — so the menu always matches
# however many language files you've actually got, not a hardcoded list.
LANG_NAMES=()
LANG_FILES=()
discover_languages() {
    local dir
    dir=$(find_wordlist_dir) || die "No language wordlists found. Put *_words.txt files inside KRACK_DICTIONARY, wordlists, all, or beside KRACK.sh, then try again."
    LANG_NAMES=()
    LANG_FILES=()
    local -a pairs=()
    local f base disp
    while IFS= read -r f; do
        base=$(basename "$f")
        base=${base%_words.txt}
        disp=${base//_/ }
        disp=$(printf '%s' "$disp" | awk '{for(i=1;i<=NF;i++){$i=toupper(substr($i,1,1)) substr($i,2)} print}')
        pairs+=("$disp"$'\t'"$f")
    done < <(find -L "$dir" -maxdepth 1 -type f -name '*_words.txt' 2>/dev/null)
    (( ${#pairs[@]} > 0 )) || die "No *_words.txt files found in $dir"
    local line
    while IFS=$'\t' read -r disp f; do
        LANG_NAMES+=("$disp")
        LANG_FILES+=("$f")
    done < <(printf '%s\n' "${pairs[@]}" | sort)
}

# Sets CHOSEN_LANG_FILE / CHOSEN_LANG_NAME from a numbered pick.
CHOSEN_LANG_FILE=''
CHOSEN_LANG_NAME=''
choose_language() {
    discover_languages
    printf '\n'

    # Show two columns at a time. Each column holds up to 15 entries:
    # 1-15 beside 16-30, then 31-45 beside 46-60, and so on.
    local -a language_grid=()
    mapfile -t language_grid < <(
        python3 -c '
import sys, unicodedata

names = sys.argv[1:]

def display_width(value):
    total = 0
    for char in value:
        if unicodedata.combining(char) or unicodedata.category(char) in ("Mn", "Me", "Cf"):
            continue
        total += 2 if unicodedata.east_asian_width(char) in ("W", "F") else 1
    return total

def pad(value, width):
    return value + (" " * max(0, width - display_width(value)))

for start in range(0, len(names), 30):
    left = list(range(start, min(start + 15, len(names))))
    right = list(range(start + 15, min(start + 30, len(names))))

    left_title = f"{left[0] + 1}-{left[-1] + 1}" if left else ""
    right_title = f"{right[0] + 1}-{right[-1] + 1}" if right else ""

    left_cells = [f"{i + 1:>2}) {names[i]}" for i in left]
    right_cells = [f"{i + 1:>2}) {names[i]}" for i in right]

    left_width = max([display_width(left_title)] + [display_width(x) for x in left_cells])
    right_width = max([display_width(right_title)] + [display_width(x) for x in right_cells])

    if start:
        print("")
    print(pad(left_title, left_width) + "    " + pad(right_title, right_width))
    for row in range(15):
        left_value = left_cells[row] if row < len(left_cells) else ""
        right_value = right_cells[row] if row < len(right_cells) else ""
        print(pad(left_value, left_width) + "    " + pad(right_value, right_width))
' "${LANG_NAMES[@]}"
    )

    box "$CYN" "Choose a language's wordlist (${#LANG_NAMES[@]} available)" "${language_grid[@]}"

    local pick=''
    ask pick "Choose [1-${#LANG_NAMES[@]}]" "1"
    [[ $pick =~ ^[0-9]+$ ]] || die "must be numeric"
    (( pick >= 1 && pick <= ${#LANG_NAMES[@]} )) || die "invalid choice"
    CHOSEN_LANG_FILE="${LANG_FILES[$(( pick - 1 ))]}"
    CHOSEN_LANG_NAME="${LANG_NAMES[$(( pick - 1 ))]}"
    note "using $CHOSEN_LANG_NAME (${CHOSEN_LANG_FILE})"
}

# The three readers below replace embeddedsource/_random/_range. They're
# written in Python rather than awk because this system's awk (mawk) only
# counts bytes, not Unicode characters — fine for English, wrong for
# every script that uses multi-byte UTF-8 (Arabic, Chinese, Igbo's
# dotted vowels, etc.). Python's len()/str.lower() are correct for all
# of them without needing a per-language special case.
#
# Each line's content before any tab is taken (several language files
# carry a romanisation or gloss after a tab; this drops that and keeps
# just the word itself), a leading "*" marker some files use is
# stripped, and everything is lowercased for scripts that have case —
# a no-op for scripts that don't.

langsource() {
    local file=$1 count=$2 out=$3
    local maxlen; maxlen=$(effective_maxwordlen)
    python3 -c '
import sys
path, maxlen, count = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
seen = set()
out = []
with open(path, encoding="utf-8", errors="ignore") as f:
    for line in f:
        w = line.split("\t", 1)[0].strip().lstrip("*").strip()
        if not w:
            continue
        if len(w) > maxlen:
            continue
        wl = w.lower()
        if wl in seen:
            continue
        seen.add(wl)
        out.append(wl)
        if len(out) >= count:
            break
sys.stdout.write("\n".join(out))
if out:
    sys.stdout.write("\n")
' "$file" "$maxlen" "$count" > "$out"
    [[ -s $out ]]
}

langsource_random() {
    local file=$1 count=$2 out=$3
    local maxlen; maxlen=$(effective_maxwordlen)
    python3 -c '
import sys, random
path, maxlen, count = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
seen = set()
pool = []
with open(path, encoding="utf-8", errors="ignore") as f:
    for line in f:
        w = line.split("\t", 1)[0].strip().lstrip("*").strip()
        if not w:
            continue
        if len(w) > maxlen:
            continue
        wl = w.lower()
        if wl in seen:
            continue
        seen.add(wl)
        pool.append(wl)
random.shuffle(pool)
out = pool[:count]
sys.stdout.write("\n".join(out))
if out:
    sys.stdout.write("\n")
' "$file" "$maxlen" "$count" > "$out"
    [[ -s $out ]]
}

# rangeinput can be "X-Y" (two characters, in any script) or a single
# character X (meaning: words starting with exactly that character).
# count may be a number or "all".
langsource_range() {
    local file=$1 rangeinput=$2 count=$3 out=$4
    local maxlen; maxlen=$(effective_maxwordlen)
    python3 -c '
import sys
path, maxlen, rangeinput, count = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4]
rangeinput = rangeinput.strip()
if "-" in rangeinput:
    a, b = rangeinput.split("-", 1)
    lo_c = (a.strip()[:1] or "a").lower()
    hi_c = (b.strip()[:1] or lo_c).lower()
else:
    lo_c = hi_c = (rangeinput[:1] or "a").lower()
if lo_c > hi_c:
    lo_c, hi_c = hi_c, lo_c
seen = set()
pool = []
with open(path, encoding="utf-8", errors="ignore") as f:
    for line in f:
        w = line.split("\t", 1)[0].strip().lstrip("*").strip()
        if not w:
            continue
        if len(w) > maxlen:
            continue
        wl = w.lower()
        if not wl or not (lo_c <= wl[0] <= hi_c):
            continue
        if wl in seen:
            continue
        seen.add(wl)
        pool.append(wl)
pool.sort()
if count != "all":
    pool = pool[: int(count)]
sys.stdout.write("\n".join(pool))
if pool:
    sys.stdout.write("\n")
' "$file" "$maxlen" "$rangeinput" "$count" > "$out"
    [[ -s $out ]]
}


# ─────────────────────────────────────────────────────────────
# PARAM COLLECTORS
# ─────────────────────────────────────────────────────────────

collectmix() {
    box "$CYN" "[MODE 1] Default word + Wordlist / Name / Word Mixer"
    ask MIXBASE "Default word (e.g. John)"
    [[ -n $MIXBASE ]] || die "default word required"

    box "$CYN" "Source for words/names to mix with \"$MIXBASE\"" \
        "  1) Wordlist file (enter the path to the file)" \
        "  2) Default name generator " \
        "  3) Default word generator "
    local src=''
    ask src "Choose source [1-3]" "1"
    MIXSOURCE=$src

    # Always initialise these so set -u never blows up
    MIXWL=''
    MIXNAMECOUNT=0
    MIXWORDCOUNT=0

    case $src in
        1)
            ask MIXWL "Path to wordlist file"
            [[ -f $MIXWL ]] || die "not a file: $MIXWL"
            ;;
        2)
            ensuremods faker names mimesis
            ask MIXNAMECOUNT "How many unique names to generate?" "5000"
            [[ $MIXNAMECOUNT =~ ^[0-9]+$ ]] || die "must be numeric"
            (( MIXNAMECOUNT > 0 )) || die "count must be > 0"
            ;;
        3)
            choose_language
            local wlmode=''
            box "$CYN" "$CHOSEN_LANG_NAME — how to pull words" \
                "  1) First N words (alphabetical order)" \
                "  2) N random words" \
                "  3) Alphabetical range"
            ask wlmode "Choose [1-3]" "1"

            MIXWL="$WORKDIR/mixwords.txt"
            case $wlmode in
                1)
                    ask MIXWORDCOUNT "How many unique dictionary words to use?" "10000"
                    [[ $MIXWORDCOUNT =~ ^[0-9]+$ ]] || die "must be numeric"
                    (( MIXWORDCOUNT > 0 )) || die "count must be > 0"
                    langsource "$CHOSEN_LANG_FILE" "$MIXWORDCOUNT" "$MIXWL" || die "could not build dictionary word list"
                    ;;
                2)
                    ask MIXWORDCOUNT "How many random unique words to use?" "10000"
                    [[ $MIXWORDCOUNT =~ ^[0-9]+$ ]] || die "must be numeric"
                    (( MIXWORDCOUNT > 0 )) || die "count must be > 0"
                    langsource_random "$CHOSEN_LANG_FILE" "$MIXWORDCOUNT" "$MIXWL" || die "could not build dictionary word list"
                    ;;
                3)
                    local rangeinput=''
                    ask rangeinput "Starting character, or 'start-end' for a range (any script)" "a-z"
                    [[ -n $rangeinput ]] || die "range input required"
                    ask MIXWORDCOUNT "How many words to use from this range? (or 'all')" "10000"
                    if [[ ${MIXWORDCOUNT,,} == all ]]; then
                        MIXWORDCOUNT=all
                        note "using every word in range $rangeinput (no count cap)"
                    else
                        [[ $MIXWORDCOUNT =~ ^[0-9]+$ ]] || die "must be numeric or 'all'"
                        (( MIXWORDCOUNT > 0 )) || die "count must be > 0"
                    fi
                    langsource_range "$CHOSEN_LANG_FILE" "$rangeinput" "$MIXWORDCOUNT" "$MIXWL" || die "could not build dictionary word list"
                    ;;
                *) die "invalid choice" ;;
            esac
            ;;
        *) die "invalid source" ;;
    esac

    MIXWITHNUMS=0
    MIXWITHSPECIALS=0
    MIXWITHLEET=0
    MIXNUMSTART=0
    MIXNUMEND=999
    MIXNUMSBETWEEN=0
    MIXSPECIALSBETWEEN=0

    # ── 1) numbers, independently of specials ──
    if confirm "Also mix with numbers?"; then
        MIXWITHNUMS=1
        local range=''
        ask range "Number range (single N → 0-N, or START-END)" "0-999"
        if [[ $range =~ ^[0-9]+-[0-9]+$ ]]; then
            MIXNUMSTART=${range%-*}
            MIXNUMEND=${range#*-}
        elif [[ $range =~ ^[0-9]+$ ]]; then
            MIXNUMSTART=0
            MIXNUMEND=$range
        else
            die "invalid range format"
        fi
        (( MIXNUMSTART <= MIXNUMEND )) || die "start must be <= end"
        note "numbers will run $MIXNUMSTART → $MIXNUMEND (inclusive)"

        if confirm "Mix numbers BETWEEN letters?"; then
            MIXNUMSBETWEEN=1
            note "numbers will be spliced into every letter position, start to end"
        else
            note "numbers will only be appended/prepended, not spliced mid-word"
        fi
    fi

    # ── 2) special characters / separators, independently of leet-speak ──
    if confirm "Also add special characters / separators?"; then
        MIXWITHSPECIALS=1
        if confirm "Mix special characters BETWEEN letters?"; then
            MIXSPECIALSBETWEEN=1
            note "special characters will be spliced into every letter position, start to end"
        else
            note "special characters will only sit between the base word and the dictionary word"
        fi
    else
        note "no specials — plain concatenation only"
    fi

    # ── 3) leet-speak substitution, fully separate from specials — this used
    # to be forced on whenever specials were chosen; now it's its own yes/no
    # (T/t→7, E/e→3, A/a→4, O/o→0, S/s→5, I/i & L/l→1, B/b→8, G/g→9, Z/z→3) ──
    if confirm "Also substitute letters with numbers?"; then
        MIXWITHLEET=1
        note "leet-speak substitution will be generated as its own variant"
    else
        note "no leet-speak substitution"
    fi

    # ── upper/lowercase mixing is now optional, not forced ──
    MIXWITHCASE=1
    if confirm "Skip upper/lowercase mixing (keep output in plain lowercase only)?"; then
        MIXWITHCASE=0
        note "case mixing disabled — output stays in plain lowercase"
    fi

    # streammix() reads these via os.environ, so they must actually be
    # exported — without this they're invisible to the Python subprocess
    # and silently never apply no matter what was answered above.
    export MIXWITHSPECIALS MIXSPECIALSBETWEEN MIXNUMSBETWEEN MIXWITHLEET MIXWITHCASE

    # ── pre-flight size warning ──
    # CASE_MAX=64 means a single ~20-letter word (the MAXWORDLEN cap above)
    # can already expand to just over a million case variants on its own; a
    # large word count ("all" across a wide letter range especially) times
    # that, times the number/special mixing on top, adds up to a genuinely
    # long run. This mirrors Mode 2's existing large-keyspace warning.
    local wordcount=0
    case $MIXSOURCE in
        1) wordcount=$(wc -l < "$MIXWL" 2>/dev/null || echo 0) ;;
        2) wordcount=$MIXNAMECOUNT ;;
        3) wordcount=$(wc -l < "$MIXWL" 2>/dev/null || echo 0) ;;
    esac
    if (( wordcount > 5000 )); then
        warn "source has $wordcount words, CASE_MAX=$CASE_MAX, and mix-between-letters options can multiply that heavily."
        warn "This may take a long time and produce a very large file."
        confirm "Continue anyway?" || die "aborted"
    fi
}

collectbrute() {
    box "$GRN" "[MODE 2] Alphanumeric Combination Generator" \
        "  1) alphanumeric" \
        "  2) alphanumeric + specials" \
        "  3) custom"
    local p=''
    ask p "Preset [1-3]" "2"
    case $p in
        1) BRUTECHARSET=$ALNUM ;;
        2) BRUTECHARSET=$ALNUM$SPECIALS ;;
        3) ask BRUTECHARSET "Custom charset" ;;
        *) die "invalid preset" ;;
    esac
    [[ -n $BRUTECHARSET ]] || die "charset required"

    if confirm "Also mix in letters from another language/script (e.g. Igbo, Chinese, Arabic)?"; then
        box "$GRN" "Extra alphabet to mix in" \
            "   1) Igbo (ị ọ ụ ṅ)" \
            "   2) Yoruba (ẹ ọ ṣ)" \
            "   3) Akan / Twi (ɛ ɔ)" \
            "   4) Ewe (ɖ ƒ ɣ ʋ ŋ)" \
            "   5) Hausa (ɓ ɗ ƙ ƴ)" \
            "   6) Vietnamese (ă â đ ê ô ơ ư)" \
            "   7) Turkish (ç ğ ı ö ş ü)" \
            "   8) Polish (ą ć ę ł ń ó ś ź ż)" \
            "   9) Czech (á č ď é ě í ň ř š ť ú ů ý ž)" \
            "  10) Greek alphabet (α β γ ... ω)" \
            "  11) Russian / Cyrillic (а б в ... я)" \
            "  12) Arabic (ا ب ت ث ج ... ي)" \
            "  13) Hebrew (א ב ג ... ת)" \
            "  14) Chinese — common characters" \
            "  15) Korean Hangul (consonants + vowels)" \
            "  16) Japanese Hiragana (あ い う ... ん)"
        local extrapick=''
        ask extrapick "Choose [1-16]" "1"
        local extrachars=''
        case $extrapick in
            1)  extrachars='ịọụṅỊỌỤṄ' ;;
            2)  extrachars='ẹọṣẸỌṢáàÁÀ' ;;
            3)  extrachars='ɛɔƐƆ' ;;
            4)  extrachars='ɖƒɣʋŋƉƑƔƲŊ' ;;
            5)  extrachars='ɓɗƙƴƁƊƘƳ' ;;
            6)  extrachars='ăâđêôơưĂÂĐÊÔƠƯắằẳẵặấầẩẫậ' ;;
            7)  extrachars='çğıiöşüÇĞİIÖŞÜ' ;;
            8)  extrachars='ąćęłńóśźżĄĆĘŁŃÓŚŹŻ' ;;
            9)  extrachars='áčďéěíňřšťúůýžÁČĎÉĚÍŇŘŠŤÚŮÝŽ' ;;
            10) extrachars='αβγδεζηθικλμνξοπρστυφχψωΑΒΓΔΕΖΗΘΙΚΛΜΝΞΟΠΡΣΤΥΦΧΨΩ' ;;
            11) extrachars='абвгдежзийклмнопрстуфхцчшщъыьэюяАБВГДЕЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ' ;;
            12) extrachars='ابتثجحخدذرزسشصضطظعغفقكلمنهوي' ;;
            13) extrachars='אבגדהוזחטיכלמנסעפצקרשת' ;;
            14) extrachars='的一是了我不人在他有这中大来上国个到说们为子和你地出道也时年得就那要下以生会自着去之过家学对可她里后小么心多天而能好都然没日于起只识成主发业本去把性好应开它合还因由其些然前外天政四日那社义事平形相全表间样与关各重新线内数正心反你明看原又么利比或但质气第向道命此变条只没结解问意建月公无系军很情者最立代想已通并提直题党程展五果料象员革位入常文总次品式活设及管特件长求老头基资边流路级少图山统接知较将组见计别她手角期根论运农指几九区强放决西被干做必战先回则任取据处队南给色光门即保治北造百规热领七海口东导器压志世金增争济阶油思术极交受联什认六共权收证改清己美再采转更单风切打白教速花带安场身车例真务具万每目至达走积示议声报斗完类八离华名确才科张信马节话米整空元况今集温传土许步群广石记需段研界拉诗达往确山区' ;;
            15) extrachars='ㄱㄴㄷㄹㅁㅂㅅㅇㅈㅊㅋㅌㅍㅎㅏㅑㅓㅕㅗㅛㅜㅠㅡㅣ' ;;
            16) extrachars='あいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほまみむめもやゆよらりるれろわをん' ;;
            *)  die "invalid choice" ;;
        esac
        [[ -n $extrachars ]] || die "invalid choice"
        local extra_char_count
        extra_char_count=$(python3 -c 'import sys; print(len(sys.argv[1]))' "$extrachars")
        note "added $extra_char_count extra character(s) to the charset"
        BRUTECHARSET+="$extrachars"
    fi

    ask BRUTEMINLEN "Min length" "1"
    ask BRUTEMAXLEN "Max length (recommended ≤12, unlimited allowed)" "4"
    [[ $BRUTEMINLEN =~ ^[0-9]+$ && $BRUTEMAXLEN =~ ^[0-9]+$ ]] || die "lengths must be numeric"
    (( BRUTEMINLEN >= 1 && BRUTEMINLEN <= BRUTEMAXLEN )) || die "invalid length range"

    if (( BRUTEMAXLEN > 12 )); then
        warn "Max length $BRUTEMAXLEN is very large — generation may take extreme time/memory/disk."
        warn "With great power comes great responsibility."
        confirm "Really continue with max length $BRUTEMAXLEN?" || die "aborted"
    fi

    local esttotal estsize
    esttotal=$(python3 -c '
import sys
cs, mn, mx = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
print(sum(len(cs)**l for l in range(mn, mx + 1)))
' "$BRUTECHARSET" "$BRUTEMINLEN" "$BRUTEMAXLEN")
    estsize=$(python3 -c '
import sys
n = int(sys.argv[1])
for u in ("B", "KiB", "MiB", "GiB", "TiB", "PiB", "EiB"):
    if n < 1024:
        print("%.1f %s" % (n, u)); break
    n /= 1024
else:
    print("%.1f ZiB" % n)
' "$esttotal")

    local charset_count
    charset_count=$(python3 -c 'import sys; print(len(sys.argv[1]))' "$BRUTECHARSET")
    printf '\n[ESTIMATION]\n  charset size: %s\n  length range: %s-%s\n  total combos: %s\n  est. size:    %s\n' \
        "$charset_count" "$BRUTEMINLEN" "$BRUTEMAXLEN" "$esttotal" "$estsize"
    confirm "Proceed with FULL generation?" || die "aborted"
}

collectpattern() {
    box "$YEL" "[MODE 3] Pattern Match Generator" \
        "  @ = lowercase letter" \
        "  , = uppercase letter" \
        "  % = digit" \
        "  ^ = common symbol" \
        "  - = substitution flag (prompted)" \
        "  . = alnum + specials (asks length, no max)" \
        "  any other character = literal" \
        "" \
        "  @@%%      → two lower + two digits" \
        "  boy%%%%   → boy0000 … boy9999" \
        "  boy@,%^-  → boyaA1\$hello (with - = hello)" \
        "  -bo.y     → word + bo + every combo + y"

    ask PATPATTERN "Pattern"
    [[ -n $PATPATTERN ]] || die "pattern required"

    # ── collect substitutions for every '-' flag ──
    PATPOOLFILES=()
    local nflags=0
    nflags=$(printf '%s' "$PATPATTERN" | tr -cd '-' | wc -c)
    nflags=${nflags//[^0-9]/}
    nflags=${nflags:-0}

    if (( nflags > 0 )); then
        printf '\n[i] Pattern contains %s substitution flag(s).\n' "$nflags"
        local k opt val cnt pf
        for (( k = 0; k < nflags; k++ )); do
            pf="$WORKDIR/patpool_$k.txt"
            box "$YEL" "Substitution for flag -[$((k+1))] of $nflags" \
                "  1) Type the replacement text" \
                "  2) Use the built-in dictionary wordlist" \
                "     (then: random, or a letter range)" \
                "  3) Use a wordlist file from your device"
            opt=''
            ask opt "Choose [1-3]" "1"
            case $opt in
                1)
                    val=''
                    ask val "Replacement text for -[$((k+1))]"
                    [[ -n $val ]] || die "replacement text required for -[$((k+1))]"
                    printf '%s\n' "$val" > "$pf"
                    ;;
                3)
                    local wlpath=''
                    ask wlpath "Path to wordlist file for -[$((k+1))]"
                    [[ -f $wlpath ]] || die "not a file: $wlpath"
                    # Copy rather than reference directly, so the pool file
                    # behaves exactly like every other substitution source
                    # and isn't affected by anything happening to the
                    # original file later.
                    cp -- "$wlpath" "$pf"
                    [[ -s $pf ]] || die "wordlist file is empty: $wlpath"
                    note "using $(wc -l < "$pf") line(s) from $wlpath for -[$((k+1))]"
                    ;;
                2)
                    choose_language
                    local how='' rangeinput=''
                    box "$YEL" "$CHOSEN_LANG_NAME — how to pull words" \
                        "  1) Pick at random" \
                        "  2) Alphabetical range"
                    ask how "Choose [1-2]" "1"
                    case $how in
                        1)
                            cnt=''
                            ask cnt "How many random words for -[$((k+1))]?" "500"
                            [[ $cnt =~ ^[0-9]+$ ]] || die "must be numeric"
                            (( cnt > 0 )) || die "count must be > 0"
                            langsource_random "$CHOSEN_LANG_FILE" "$cnt" "$pf" || die "could not build dictionary word list"
                            ;;
                        2)
                            ask rangeinput "Starting character, or 'start-end' for a range (any script)" "a-z"
                            [[ -n $rangeinput ]] || die "range input required"
                            cnt=''
                            ask cnt "How many words from this range? (or 'all')" "500"
                            if [[ ${cnt,,} == all ]]; then
                                cnt=all
                                note "using every word in range $rangeinput (no count cap)"
                            else
                                [[ $cnt =~ ^[0-9]+$ ]] || die "must be numeric or 'all'"
                                (( cnt > 0 )) || die "count must be > 0"
                            fi
                            langsource_range "$CHOSEN_LANG_FILE" "$rangeinput" "$cnt" "$pf" || die "could not build dictionary word list"
                            ;;
                        *) die "invalid choice" ;;
                    esac
                    ;;
                *) die "invalid choice" ;;
            esac
            PATPOOLFILES+=("$pf")
        done
    fi

    # ── each "." asks for a combo length. There is no maximum. ──
    local ndots=0 dlen='' didx=0
    ndots=$(printf '%s' "$PATPATTERN" | tr -cd '.' | wc -c)
    ndots=${ndots//[^0-9]/}
    ndots=${ndots:-0}
    local -a dotlens=()
    if (( ndots > 0 )); then
        printf '\n[i] Pattern contains %s alphanumeric + special flag(s) (.).\n' "$ndots"
        printf '[i] Each . emits every combo of that length: a-z, A-Z, 0-9, then specials.\n'
        printf '[i] No maximum length. Other letters in the pattern still get every case mix.\n'
        for (( didx = 0; didx < ndots; didx++ )); do
            dlen=''
            ask dlen "Length for .[$((didx+1))] of $ndots" "4"
            [[ $dlen =~ ^[0-9]+$ ]] || die "length must be numeric"
            (( dlen >= 1 )) || die "length must be >= 1"
            if (( dlen >= 5 )); then
                warn "length $dlen has no cap — output can be enormous and very slow"
            fi
            dotlens+=("$dlen")
        done
    fi

    # ── rebuild the pattern with placeholders ──
    # \x01N\x02 = substitution pool N
    # \x03LEN\x04 = "." combo of length LEN (alphanumeric + specials)
    # Build placeholders by Unicode character, not Bash byte offsets.
    # This preserves characters such as Igbo dotted vowels and Arabic text.
    local pattern_char_count
    pattern_char_count=$(python3 -c 'import sys; print(len(sys.argv[1]))' "$PATPATTERN")
    PATPLACEHOLDER=$(python3 -c '
import sys
pattern = sys.argv[1]
dot_lengths = iter(sys.argv[2:])
pool_index = 0
parts = []
for char in pattern:
    if char == "-":
        parts.append(chr(1) + str(pool_index) + chr(2))
        pool_index += 1
    elif char == ".":
        parts.append(chr(3) + next(dot_lengths) + chr(4))
    else:
        parts.append(char)
sys.stdout.write("".join(parts))
' "$PATPATTERN" "${dotlens[@]}")

    ask PATMIN "Min length (atoms)" "$pattern_char_count"
    ask PATMAX "Max length (atoms)" "$pattern_char_count"
    [[ $PATMIN =~ ^[0-9]+$ && $PATMAX =~ ^[0-9]+$ ]] || die "lengths must be numeric"
    (( PATMIN >= 1 && PATMIN <= PATMAX )) || die "invalid length range"

    # ── upper/lowercase mixing is now optional, not forced ──
    PATWITHCASE=1
    if confirm "Skip upper/lowercase mixing (keep output exactly as the pattern builds it)?"; then
        PATWITHCASE=0
        note "case mixing disabled — @ stays lowercase, , stays uppercase, as literally typed"
    fi
    export PATWITHCASE
}

collectprofiler() {
    box "$MAG" "[MODE 4] Password Profiler"
    printf 'Answer the following (press Enter to skip):\n'
    local fname='' lname='' nick='' bday='' partner='' pet='' company='' team='' phone=''
    ask fname "Target first name"
    ask lname "Target last name"
    ask nick "Nickname"
    ask bday "Birthdate (DDMMYYYY)"
    ask partner "Partner name"
    ask pet "Pet name"
    ask company "Company/Work"
    ask team "Favorite team/band"
    ask phone "Phone number"

    # streamprofiler()'s own all_case_variants() already expands every token
    # into every upper/lower permutation, so feeding it multiple case-forms
    # of the SAME word (raw, Capitalized, UPPER, lower) here was redundant:
    # each one re-derives the exact same permutation set, which is why every
    # unique combo came out tripled (or quadrupled). One base form per field
    # is enough — the case expansion happens once, downstream, per word.
    local -a raw=()
    if [[ -n $fname ]];   then raw+=("$fname"); fi
    if [[ -n $lname ]];   then raw+=("$lname"); fi
    if [[ -n $nick ]];    then raw+=("$nick"); fi
    if [[ -n $partner ]]; then raw+=("$partner"); fi
    if [[ -n $pet ]];     then raw+=("$pet"); fi
    if [[ -n $company ]]; then raw+=("$company"); fi
    if [[ -n $team ]];    then raw+=("$team"); fi
    if [[ -n $phone ]];   then raw+=("$phone"); fi
    if [[ -n $bday ]] && [[ $bday =~ ^[0-9]{8}$ ]]; then
        local bDD=${bday:0:2} bMM=${bday:2:2} bYYYY=${bday:4:4}
        local bYY=${bYYYY:2:2}
        raw+=(
            "$bday"                     # DDMMYYYY, as typed
            "${bMM}${bDD}${bYYYY}"       # MMDDYYYY
            "${bYYYY}${bMM}${bDD}"       # YYYYMMDD
            "${bYYYY}${bDD}${bMM}"       # YYYYDDMM
            "${bDD}${bMM}${bYY}"         # DDMMYY
            "${bMM}${bDD}${bYY}"         # MMDDYY
            "${bYY}${bMM}${bDD}"         # YYMMDD
            "${bYY}${bDD}${bMM}"         # YYDDMM
            "${bDD}${bMM}"               # DDMM
            "${bMM}${bDD}"               # MMDD
            "$bDD" "$bMM" "$bYYYY" "$bYY"  # each part alone
        )
    elif [[ -n $bday ]]; then
        # Didn't match DDMMYYYY — still use whatever was typed, as-is.
        raw+=("$bday")
    fi

    box "$MAG" "Custom keywords related to the person" \
        "  1) Type them yourself (comma-separated)" \
        "  2) Use default dictionary words (built-in wordlist)" \
        "  3) Use a wordlist file"
    local copt=''
    ask copt "Choose [1-3]" "1"
    case $copt in
        1)
            local customkw=''
            ask customkw "Custom keywords (comma-separated)"
            if [[ -n $customkw ]]; then
                local -a extra=()
                IFS=',' read -ra extra <<<"$customkw"
                raw+=("${extra[@]}")
            fi
            ;;
        2)
            choose_language
            local tmpwords="$WORKDIR/profwords.txt"
            local how=''
            box "$MAG" "$CHOSEN_LANG_NAME — how to pull words" \
                "  1) First N words (alphabetical order)" \
                "  2) N random words" \
                "  3) Alphabetical range"
            ask how "Choose [1-3]" "1"
            case $how in
                1)
                    local wcount=''
                    ask wcount "How many dictionary words to add?" "2000"
                    [[ $wcount =~ ^[0-9]+$ ]] || die "must be numeric"
                    (( wcount > 0 )) || die "count must be > 0"
                    langsource "$CHOSEN_LANG_FILE" "$wcount" "$tmpwords" || die "could not build dictionary word list"
                    ;;
                2)
                    local wcount=''
                    ask wcount "How many random dictionary words to add?" "2000"
                    [[ $wcount =~ ^[0-9]+$ ]] || die "must be numeric"
                    (( wcount > 0 )) || die "count must be > 0"
                    langsource_random "$CHOSEN_LANG_FILE" "$wcount" "$tmpwords" || die "could not build dictionary word list"
                    ;;
                3)
                    local rangeinput='' wcount=''
                    ask rangeinput "Starting character, or 'start-end' for a range (any script)" "a-z"
                    [[ -n $rangeinput ]] || die "range input required"
                    ask wcount "How many words from this range? (or 'all')" "2000"
                    if [[ ${wcount,,} == all ]]; then
                        wcount=all
                        note "using every word in range $rangeinput (no count cap)"
                    else
                        [[ $wcount =~ ^[0-9]+$ ]] || die "must be numeric or 'all'"
                        (( wcount > 0 )) || die "count must be > 0"
                    fi
                    langsource_range "$CHOSEN_LANG_FILE" "$rangeinput" "$wcount" "$tmpwords" || die "could not build dictionary word list"
                    ;;
                *) die "invalid choice" ;;
            esac
            while IFS= read -r w; do
                [[ -n $w ]] && raw+=("$w")
            done < "$tmpwords"
            ;;
        3)
            local wlpath=''
            ask wlpath "Path to wordlist file"
            [[ -f $wlpath ]] || die "not a file: $wlpath"
            while IFS= read -r w; do
                w=${w%%$'\r'}
                [[ -n $w ]] && raw+=("$w")
            done < "$wlpath"
            ;;
        *) die "invalid choice" ;;
    esac

    PROFWITHSPECIALS=0
    PROFSPECIALSBETWEEN=0
    if confirm "Also mix special characters into each token (e.g. p@ss, pa\$s, pas\$)?"; then
        PROFWITHSPECIALS=1
        if confirm "Mix BETWEEN letters at every position too (not just appended at the end)?"; then
            PROFSPECIALSBETWEEN=1
            note "special characters will be spliced into every letter position of each token"
        else
            note "special characters will only be appended, as before"
        fi
    fi
    # ── upper/lowercase mixing is now optional, not forced ──
    PROFWITHCASE=1
    if confirm "Skip upper/lowercase mixing (keep output in plain lowercase only)?"; then
        PROFWITHCASE=0
        note "case mixing disabled — output stays in plain lowercase"
    fi

    # streamprofiler() reads these via os.environ, so they must be exported.
    export PROFWITHSPECIALS PROFSPECIALSBETWEEN PROFWITHCASE

    PROFTOKENS=()
    local t u dup
    for t in "${raw[@]}"; do
        [[ -n $t ]] || continue
        dup=0
        for u in "${PROFTOKENS[@]:-}"; do
            if [[ $u == "$t" ]]; then dup=1; break; fi
        done
        (( dup )) || PROFTOKENS+=("$t")
    done
    (( ${#PROFTOKENS[@]} > 0 )) || die "no tokens supplied"
    note "collected ${#PROFTOKENS[@]} unique tokens"

    # ── pre-flight size warning ──
    # Every ASCII-printable special character, plus pairwise AND three-way
    # token combinations, means the keyspace now grows roughly with the
    # CUBE of the token count, not linearly — worth flagging before a large
    # token set turns into a very long run / very large file.
    if (( ${#PROFTOKENS[@]} > 10 )); then
        warn "${#PROFTOKENS[@]} tokens, full ASCII specials, and 3-way token combining can multiply that heavily."
        warn "This may take a long time and produce a very large file."
        confirm "Continue anyway?" || die "aborted"
    fi
}

# ─────────────────────────────────────────────────────────────
# STREAM EMITTERS
# ─────────────────────────────────────────────────────────────

streammix() {
    local venv_py="${XDG_DATA_HOME:-$HOME/.local/share}/wordlist_gen/venv/bin/python"
    # fall back to system python3 if venv not yet created
    [[ -x $venv_py ]] || venv_py=python3

    local arg4
    case $MIXSOURCE in
        1) arg4=$MIXWL ;;
        2) arg4=$MIXNAMECOUNT ;;
        3) arg4=$MIXWL ;;
        *) arg4=0 ;;
    esac

    "$venv_py" -c '
import sys, os, string
BATCH = int(sys.argv[1])
base  = sys.argv[2]
src   = sys.argv[3]
arg4  = sys.argv[4]
withnums = int(sys.argv[5])
nstart = int(sys.argv[6])
nend   = int(sys.argv[7])
start_off = int(sys.argv[8]) if len(sys.argv) > 8 else 0
max_lines = int(sys.argv[9]) if len(sys.argv) > 9 else 0
withspecials = int(os.environ.get("MIXWITHSPECIALS", "0"))
specialsbetween = int(os.environ.get("MIXSPECIALSBETWEEN", "0"))
numsbetween = int(os.environ.get("MIXNUMSBETWEEN", "0"))
withleet = int(os.environ.get("MIXWITHLEET", "0"))
withcase = int(os.environ.get("MIXWITHCASE", "1"))
CASE_MAX = int(os.environ.get("CASE_MAX", "12"))

# Every ASCII-printable special character (string.punctuation), matching
# the richer specials sets modes 2 and 3 already use.
seps = list(string.punctuation) if withspecials else []
# Leet-speak is now fully independent of specials — its own yes/no upstream.
# T/t->7  E/e->3  A/a->4  O/o->0  S/s->5  I/i & L/l->1  B/b->8  G/g->9  Z/z->3
LEET_MAP = {
    "a": "4", "A": "4", "e": "3", "E": "3", "i": "1", "I": "1",
    "l": "1", "L": "1", "o": "0", "O": "0", "s": "5", "S": "5",
    "t": "7", "T": "7", "b": "8", "B": "8", "g": "9", "G": "9",
    "z": "3", "Z": "3",
}
leet = str.maketrans(LEET_MAP)
# Symbol-leet twin, generated as its own separate variant alongside the
# numeric one above (not merged into it): A/a->@  S/s->$  I/i->!
SYM_LEET_MAP = {"a": "@", "A": "@", "s": "$", "S": "$", "i": "!", "I": "!"}
sym_leet = str.maketrans(SYM_LEET_MAP)

buf = []
emitted = 0
skipped = 0

def flush():
    if buf:
        sys.stdout.write("\n".join(buf) + "\n")
        sys.stdout.flush()
        buf.clear()

def emit(s):
    global emitted, skipped
    if skipped < start_off:
        skipped += 1
        return
    if max_lines and emitted >= max_lines:
        raise StopIteration
    buf.append(s)
    emitted += 1
    if len(buf) >= BATCH:
        flush()

def uniq(seq):
    """Order-preserving de-duplication of a candidate list."""
    seen = set()
    out = []
    for x in seq:
        if x not in seen:
            seen.add(x)
            out.append(x)
    return out

def splice_positions(s, token):
    """Insert token at every position in s, start to end (len(s)+1 slots) —
    no matter the length of s. For s="boy", token="1": 1boy, b1oy, bo1y, boy1."""
    return [s[:i] + token + s[i:] for i in range(len(s) + 1)]

def get_words():
    if src in ("1", "3"):
        with open(arg4, encoding="utf-8", errors="replace") as f:
            for line in f:
                w = line.strip()
                if w:
                    yield w
    elif src == "2":
        count = int(arg4)
        seen = set()
        gens = []
        try:
            from faker import Faker
            fake = Faker()
            gens.append(lambda: fake.first_name())
            gens.append(lambda: fake.last_name())
            gens.append(lambda: fake.name().replace(" ", ""))
        except Exception:
            pass
        try:
            import names
            gens.append(lambda: names.get_first_name())
            gens.append(lambda: names.get_last_name())
            gens.append(lambda: names.get_full_name().replace(" ", ""))
        except Exception:
            pass
        try:
            from mimesis import Person
            p = Person()
            gens.append(lambda: p.first_name())
            gens.append(lambda: p.last_name())
            gens.append(lambda: p.full_name().replace(" ", ""))
        except Exception:
            pass
        if not gens:
            gens = [lambda: "John", lambda: "Jane", lambda: "Alex"]
        i = 0
        while len(seen) < count:
            for g in gens:
                try:
                    n = g()
                    if n and n not in seen:
                        seen.add(n)
                        yield n
                        if len(seen) >= count:
                            return
                except Exception:
                    continue
            i += 1
            if i > count * 20:
                break
    else:
        return

def all_case_variants(s, max_alpha=CASE_MAX):
    """Full 2^n upper/lower permutation across every letter in the candidate.
    Falls back to common variants only when the letter count exceeds max_alpha.
    """
    chars = list(s)
    alpha_idx = [i for i, c in enumerate(chars) if c.isalpha()]
    results = set()
    if not alpha_idx:
        results.add(s)
        return results
    if len(alpha_idx) <= max_alpha:
        n = len(alpha_idx)
        for mask in range(1 << n):
            out = chars[:]
            for bit, idx in enumerate(alpha_idx):
                if mask & (1 << bit):
                    out[idx] = out[idx].upper()
                else:
                    out[idx] = out[idx].lower()
            results.add("".join(out))
    else:
        results.add(s.lower())
        results.add(s.upper())
        results.add(s.capitalize())
        results.add(s.title())
        if s:
            results.add(s[0].upper() + s[1:].lower())
    return results

def case_variants(s):
    """Upper/lowercase mixing is optional now, not forced: when it is off,
    every candidate is emitted exactly once, in its plain (lowercase/leet)
    form, with no 2^n expansion at all."""
    return all_case_variants(s) if withcase else [s]

base_lower = base.lower()
base_forms = [base_lower]
if withleet:
    base_lt = base_lower.translate(leet)
    if base_lt != base_lower:
        base_forms.append(base_lt)
    base_slt = base_lower.translate(sym_leet)
    if base_slt != base_lower and base_slt not in base_forms:
        base_forms.append(base_slt)

try:
    for w in get_words():
        # all_case_variants() already expands every candidate into all upper/
        # lower permutations, so a single lowercase base form is enough. The
        # old lower/upper/capitalize/title forms emitted each unique
        # combination exactly three times.
        forms = [w.lower()]
        if withleet:
            lt = w.lower().translate(leet)
            if lt != w.lower():
                forms.append(lt)
            slt = w.lower().translate(sym_leet)
            if slt != w.lower() and slt not in forms:
                forms.append(slt)

        for bf in base_forms:
            for v in forms:
                # plain concatenation, both orders — always produced
                base_cands = uniq([bf + v, v + bf])
                for cand in base_cands:
                    for variant in case_variants(cand):
                        emit(variant)

                # specials: either a separator between the two words (old
                # behaviour), or spliced into every letter position of the
                # combined candidate, start to end ("mix between letters")
                if withspecials:
                    if specialsbetween:
                        spliced = []
                        for sep in seps:
                            for cand in base_cands:
                                spliced.extend(splice_positions(cand, sep))
                        for cand in uniq(spliced):
                            for variant in case_variants(cand):
                                emit(variant)
                    else:
                        seped = []
                        for sep in seps:
                            seped.append(bf + sep + v)
                            seped.append(v + sep + bf)
                        for cand in uniq(seped):
                            for variant in case_variants(cand):
                                emit(variant)

                # numbers: either appended/prepended (old behaviour), or
                # spliced into every letter position, start to end, no
                # matter the word length ("mix between letters")
                if withnums:
                    for n in range(nstart, nend + 1):
                        ns = str(n)
                        if numsbetween:
                            spliced = []
                            for cand in base_cands:
                                spliced.extend(splice_positions(cand, ns))
                            for cand in uniq(spliced):
                                for variant in case_variants(cand):
                                    emit(variant)
                        else:
                            numd = [bf + ns, ns + bf, v + ns, ns + v,
                                    v + ns + bf, bf + ns + v]
                            for cand in uniq(numd):
                                for variant in case_variants(cand):
                                    emit(variant)
    flush()
except StopIteration:
    # The line limit is reached: flush the final partial batch before exiting.
    try:
        flush()
    except BrokenPipeError:
        pass
except BrokenPipeError:
    # A downstream pipe closed early; silence the Python shutdown flush error.
    try:
        os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())
    except Exception:
        pass
    sys.exit(0)
' "$BATCHSIZE" "$MIXBASE" "$MIXSOURCE" "$arg4" \
  "${MIXWITHNUMS:-0}" "${MIXNUMSTART:-0}" "${MIXNUMEND:-999}" \
  "${1:-0}" "${2:-0}"
}

streambrute() {
    python3 -c '
import sys, os, itertools
BATCH = int(sys.argv[1])
cs = sys.argv[2]
mn = int(sys.argv[3])
mx = int(sys.argv[4])
start_off = int(sys.argv[5]) if len(sys.argv) > 5 else 0
max_lines = int(sys.argv[6]) if len(sys.argv) > 6 else 0

buf = []
emitted = 0
skipped = 0

def flush():
    if buf:
        sys.stdout.write("\n".join(buf) + "\n")
        sys.stdout.flush()
        buf.clear()

def emit(s):
    global emitted, skipped
    if skipped < start_off:
        skipped += 1
        return
    if max_lines and emitted >= max_lines:
        raise StopIteration
    buf.append(s)
    emitted += 1
    if len(buf) >= BATCH:
        flush()

try:
    for l in range(mn, mx + 1):
        for combo in itertools.product(cs, repeat=l):
            emit("".join(combo))
    flush()
except StopIteration:
    # The line limit is reached: flush the final partial batch before exiting.
    try:
        flush()
    except BrokenPipeError:
        pass
except BrokenPipeError:
    # A downstream pipe closed early; silence the Python shutdown flush error.
    try:
        os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())
    except Exception:
        pass
    sys.exit(0)
' "$BATCHSIZE" "$BRUTECHARSET" "$BRUTEMINLEN" "$BRUTEMAXLEN" "${1:-0}" "${2:-0}"
}

streampattern() {
    # "." reads this. Same set Mode 2 uses for alphanumeric + specials.
    export KRACK_DOT_CHARSET="${ALNUM}${SPECIALS}"
    python3 -c '
import sys, os, itertools
BATCH = int(sys.argv[1])
pattern = sys.argv[2]
minl = int(sys.argv[3])
maxl = int(sys.argv[4])
start_off = int(sys.argv[5]) if len(sys.argv) > 5 else 0
max_lines = int(sys.argv[6]) if len(sys.argv) > 6 else 0
poolfiles = sys.argv[7:]
CASE_MAX = int(os.environ.get("CASE_MAX", "1000"))
withcase = int(os.environ.get("PATWITHCASE", "1"))

cmap = {
    "@": "abcdefghijklmnopqrstuvwxyz",
    ",": "ABCDEFGHIJKLMNOPQRSTUVWXYZ",
    "%": "0123456789",
    "^": "!@#$%^&*?[]{};:<>/\\~-_|=+"
}
buf = []
emitted = 0
skipped = 0

def flush():
    if buf:
        sys.stdout.write("\n".join(buf) + "\n")
        sys.stdout.flush()
        buf.clear()

def emit(s):
    global emitted, skipped
    if skipped < start_off:
        skipped += 1
        return
    if max_lines and emitted >= max_lines:
        raise StopIteration
    buf.append(s)
    emitted += 1
    if len(buf) >= BATCH:
        flush()

def all_case_variants(s, max_alpha=CASE_MAX):
    if not withcase:
        return [s]
    chars = list(s)
    alpha_idx = [i for i, c in enumerate(chars) if c.isalpha()]
    results = set()
    if not alpha_idx:
        results.add(s)
        return results
    if len(alpha_idx) <= max_alpha:
        n = len(alpha_idx)
        for mask in range(1 << n):
            out = chars[:]
            for bit, idx in enumerate(alpha_idx):
                if mask & (1 << bit):
                    out[idx] = out[idx].upper()
                else:
                    out[idx] = out[idx].lower()
            results.add("".join(out))
    else:
        results.add(s.lower())
        results.add(s.upper())
        results.add(s.capitalize())
        results.add(s.title())
        if s:
            results.add(s[0].upper() + s[1:].lower())
    return results

def readpool(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        vals = [line.rstrip("\n") for line in f if line.strip()]
    return vals or [""]

# Build atoms: each atom is a list of candidate strings.
# A "." flag is ("D", length): every alphanumeric + special combo of that
# length, streamed in product order (aaaa, aaab, ... zzzz, ... [[[[).
# Never pre-built, so the length has no maximum.
DOT_RAW = os.environ.get("KRACK_DOT_CHARSET", "")
_seen_cs = set()
_cs_chars = []
for _ch in DOT_RAW:
    if _ch not in _seen_cs:
        _seen_cs.add(_ch)
        _cs_chars.append(_ch)
DOT_CHARSET = "".join(_cs_chars)

atoms = []
has_dot = False
i = 0
while i < len(pattern):
    c = pattern[i]
    if c == "\x01":
        j = pattern.index("\x02", i)
        atoms.append(readpool(poolfiles[int(pattern[i+1:j])]))
        i = j + 1
    elif c == "\x03":
        j = pattern.index("\x04", i)
        atoms.append(("D", int(pattern[i+1:j])))
        has_dot = True
        i = j + 1
    elif c in cmap:
        atoms.append(list(cmap[c]))
        i += 1
    else:
        atoms.append([c])
        i += 1

if not atoms:
    atoms = [[""]]

n = len(atoms)

def dot_at(index, length):
    base = len(DOT_CHARSET)
    chars = [""] * length
    # last character varies fastest, same order as itertools.product
    for pos in range(length - 1, -1, -1):
        index, rem = divmod(index, base)
        chars[pos] = DOT_CHARSET[rem]
    return "".join(chars)

def case_variants_masked(s, vary):
    """2^n upper/lower mix, same rules as all_case_variants.
    Letters with vary[i] == False stay exactly as the "." combo wrote them.
    That combo already walks a-z and A-Z, so flipping them again would
    repeat the same password. Every other letter still mixes fully, so
    word / Word / wOrd / WORD stay distinct for each combo."""
    if not withcase:
        return [s]
    chars = list(s)
    alpha_idx = [ix for ix, ch in enumerate(chars) if vary[ix] and ch.isalpha()]
    if not alpha_idx:
        return [s]
    results = []
    seen = set()
    if len(alpha_idx) <= CASE_MAX:
        nbits = len(alpha_idx)
        for mask in range(1 << nbits):
            out = chars[:]
            for bit, idx in enumerate(alpha_idx):
                if mask & (1 << bit):
                    out[idx] = out[idx].upper()
                else:
                    out[idx] = out[idx].lower()
            val = "".join(out)
            if val not in seen:
                seen.add(val)
                results.append(val)
        return results
    low = chars[:]
    up = chars[:]
    cap = chars[:]
    first = True
    for idx in alpha_idx:
        low[idx] = low[idx].lower()
        up[idx] = up[idx].upper()
        if first:
            cap[idx] = chars[idx].upper()
            first = False
        else:
            cap[idx] = chars[idx].lower()
    for val in ("".join(low), "".join(up), "".join(cap), s):
        if val not in seen:
            seen.add(val)
            results.append(val)
    return results

def walk_dots(seq):
    count = len(seq)
    sizes = []
    for atom in seq:
        if isinstance(atom, tuple) and atom and atom[0] == "D":
            sizes.append(len(DOT_CHARSET) ** atom[1])
        else:
            sizes.append(len(atom))
    if not count or any(sz <= 0 for sz in sizes):
        return
    idx = [0] * count
    while True:
        parts = []
        vary = []
        for atom, at in zip(seq, idx):
            if isinstance(atom, tuple) and atom and atom[0] == "D":
                piece = dot_at(at, atom[1])
                parts.append(piece)
                vary.extend([False] * len(piece))
            else:
                piece = atom[at]
                parts.append(piece)
                vary.extend([True] * len(piece))
        yield "".join(parts), vary
        kpos = count - 1
        while kpos >= 0:
            idx[kpos] += 1
            if idx[kpos] < sizes[kpos]:
                break
            idx[kpos] = 0
            kpos -= 1
        else:
            return

try:
    if has_dot and not DOT_CHARSET:
        sys.stderr.write("[-] alphanumeric/special charset is empty\n")
        sys.exit(1)
    for l in range(minl, maxl + 1):
        seq = [atoms[k % n] for k in range(l)]
        if has_dot:
            for raw, vary in walk_dots(seq):
                for variant in case_variants_masked(raw, vary):
                    emit(variant)
        else:
            for combo in itertools.product(*seq):
                raw = "".join(combo)
                # expand case variants when letters are present
                for variant in all_case_variants(raw):
                    emit(variant)
    flush()
except StopIteration:
    # The line limit is reached: flush the final partial batch before exiting.
    try:
        flush()
    except BrokenPipeError:
        pass
except BrokenPipeError:
    # A downstream pipe closed early; silence the Python shutdown flush error.
    try:
        os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())
    except Exception:
        pass
    sys.exit(0)
' "$BATCHSIZE" "$PATPLACEHOLDER" "$PATMIN" "$PATMAX" "${1:-0}" "${2:-0}" \
  "${PATPOOLFILES[@]:-}"
}

streamprofiler() {
    python3 -c '
import sys, os, string
BATCH = int(sys.argv[1])
start_off = int(sys.argv[2])
max_lines = int(sys.argv[3])
tokens = sys.argv[4:]
CASE_MAX = int(os.environ.get("CASE_MAX", "12"))
profspecials = int(os.environ.get("PROFWITHSPECIALS", "0"))
profspecialsbetween = int(os.environ.get("PROFSPECIALSBETWEEN", "0"))
withcase = int(os.environ.get("PROFWITHCASE", "1"))

# Numeric leet (T=7 E=3 A=4 O=0 S=5 I/L=1 B=8 G=9 Z=3) and a symbol-leet
# twin (A=@ S=$ I=!) generated separately, so both show up as their own
# variant rather than only ever mixed together.
NUM_LEET = str.maketrans("aeiostlbgzAEIOSTLBGZ", "43105718934310571893")
SYM_LEET_MAP = {"a": "@", "A": "@", "s": "$", "S": "$", "i": "!", "I": "!"}
SYM_LEET = str.maketrans(SYM_LEET_MAP)

years = range(1990, 2031)
nums = range(1000)
# Special-character variants are generated only when the user enabled
# them in the Mode 4 prompts. The empty option keeps the plain form available.
symbols = [""] + list(string.punctuation) if profspecials else [""]
seps = [""] + list(string.punctuation) if profspecials else [""]

buf = []
emitted = 0
skipped = 0

def flush():
    if buf:
        sys.stdout.write("\n".join(buf) + "\n")
        sys.stdout.flush()
        buf.clear()

def emit(s):
    global emitted, skipped
    if skipped < start_off:
        skipped += 1
        return
    if max_lines and emitted >= max_lines:
        raise StopIteration
    buf.append(s)
    emitted += 1
    if len(buf) >= BATCH:
        flush()

def all_case_variants(s, max_alpha=CASE_MAX):
    if not withcase:
        return [s]
    chars = list(s)
    alpha_idx = [i for i, c in enumerate(chars) if c.isalpha()]
    results = set()
    if not alpha_idx:
        results.add(s)
        return results
    if len(alpha_idx) <= max_alpha:
        n = len(alpha_idx)
        for mask in range(1 << n):
            out = chars[:]
            for bit, idx in enumerate(alpha_idx):
                if mask & (1 << bit):
                    out[idx] = out[idx].upper()
                else:
                    out[idx] = out[idx].lower()
            results.add("".join(out))
    else:
        results.add(s.lower())
        results.add(s.upper())
        results.add(s.capitalize())
        results.add(s.title())
        if s:
            results.add(s[0].upper() + s[1:].lower())
    return results

def emitv(s):
    for variant in all_case_variants(s):
        emit(variant)

try:
    # ── pass 1: each token on its own (plain / numeric-leet / symbol-leet),
    # with years, numeric suffixes, specials appended or spliced in ──
    for t in tokens:
        seen = set()
        leet_forms = [t, t.translate(NUM_LEET), t.translate(SYM_LEET)]
        for v in leet_forms:
            if v in seen:
                continue
            seen.add(v)
            emitv(v)
            for y in years:
                emitv(v + str(y))
            for n in nums:
                emitv("%s%03d" % (v, n))
            for s in symbols:
                if s:
                    emitv(v + s)
            if profspecialsbetween:
                for s in symbols:
                    if not s:
                        continue
                    for i in range(len(v) + 1):
                        emitv(v[:i] + s + v[i:])

    # ── pass 2: every pair of (distinct) tokens, both orders, every
    # separator — this is what actually catches "username+DOB"-style
    # passwords, since date sub-tokens (DD, MM, YY, YYYY, DDMMYYYY, ...)
    # sit in `tokens` right alongside names, nicknames, pets, etc. ──
    for t in tokens:
        t_leet = t.translate(NUM_LEET)
        for sep in seps:
            for t2 in tokens:
                if t2 == t:
                    continue
                emitv(t + sep + t2)
                if t_leet != t:
                    emitv(t_leet + sep + t2)

    # ── pass 3: three-token combinations (e.g. firstname+lastname+year,
    # username+pet+DOB) — kept to a plain form and two separators so the
    # keyspace stays large but not unbounded. This is the "be more
    # aggressive/thorough" pass: two tokens alone often is not how real
    # people build passwords, three often is. ──
    distinct = list(dict.fromkeys(tokens))
    if len(distinct) >= 3:
        for i, t1 in enumerate(distinct):
            for j, t2 in enumerate(distinct):
                if j == i:
                    continue
                for k, t3 in enumerate(distinct):
                    if k == i or k == j:
                        continue
                    for sep in ("", "-"):
                        emitv(t1 + sep + t2 + sep + t3)
    flush()
except StopIteration:
    # The line limit is reached: flush the final partial batch before exiting.
    try:
        flush()
    except BrokenPipeError:
        pass
except BrokenPipeError:
    # A downstream pipe closed early; silence the Python shutdown flush error.
    try:
        os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())
    except Exception:
        pass
    sys.exit(0)
' "$BATCHSIZE" "${1:-0}" "${2:-0}" "${PROFTOKENS[@]}"
}

# ─────────────────────────────────────────────────────────────
# STANDALONE MODES
# ─────────────────────────────────────────────────────────────

modemix() {
    printf '\n'
    box "$CYN" "[MODE 1] Default-word + Wordlist"
    collectmix
    local out=''
    ask out "Output file" "mixedwordlist.txt"
    guardoverwrite "$out"
    note "generating..."
    streammix 0 0 > "$out"
    report "$out"
}

modebrute() {
    printf '\n'
    box "$GRN" "[MODE 2] Alphanumeric Combination Generator"
    collectbrute
    local out=''
    ask out "Output file" "bruteforce.txt"
    guardoverwrite "$out"
    note "generating (this will take a while)..."
    streambrute 0 0 > "$out"
    report "$out"
}

modepattern() {
    printf '\n'
    box "$YEL" "[MODE 3] Pattern Match Generator"
    collectpattern
    local out=''
    ask out "Output file" "patternwordlist.txt"
    guardoverwrite "$out"
    note "generating..."
    streampattern 0 0 > "$out"
    report "$out"
}

modeprofiler() {
    printf '\n'
    box "$MAG" "[MODE 4] Password Profiler"
    collectprofiler
    local out=''
    ask out "Output file" "cuppwordlist.txt"
    guardoverwrite "$out"
    note "generating..."
    streamprofiler 0 0 > "$out"
    report "$out"
}

# ─────────────────────────────────────────────────────────────
# MODE 5 — pipe into tool
# ─────────────────────────────────────────────────────────────

modepipe() {
    printf '\n'
    box "$BLU" "[MODE 5] Pipe wordlist into a tool (streaming)" \
        "" \
        "Select target tool:" \
        "  1) hashcat" \
        "  2) john the ripper" \
        "  3) aircrack-ng" \
        "  4) ffuf" \
        "  5) gobuster" \
        "  6) hydra" \
        "  7) Others (custom command with PIPE placeholder)"

    local t='' tool='' gen='' fileflag='' extra='' needsfile=0 stdintok=''
    local hashout='' hf='' hm=''
    local -a cmd=()
    ask t "Tool [1-7]"

    case $t in
        1)
            needcmd hashcat; tool=hashcat
            ask hf "Hash file"
            [[ -f $hf ]] || die "not a file: $hf"
            ask hm "Hashcat -m mode (e.g. 2500 for WPA)"
            [[ -n $hm ]] || die "hash mode required"
            hashout="$WORKDIR/hashcat_cracked.txt"
            cmd=(hashcat -m "$hm" "$hf" --stdin-timeout-abort 0 --outfile "$hashout" --outfile-format 2)
            ask extra "Extra hashcat args (blank = none)"
            if [[ -n $extra ]]; then local -a ex=(); read -ra ex <<<"$extra"; cmd+=("${ex[@]}"); fi
            ;;
        2)
            needcmd john; tool=john
            local hf='' fmt=''
            ask hf "Hash file"
            [[ -f $hf ]] || die "not a file: $hf"
            cmd=(john --stdin "$hf")
            ask fmt "Format (blank = auto-detect)"
            if [[ -n $fmt ]]; then cmd+=(--format="$fmt"); fi
            ;;
        3)
            needcmd aircrack-ng; tool=aircrack-ng
            local cap='' bssid=''
            ask cap "Capture file (.cap/.pcap)"
            [[ -f $cap ]] || die "not a file: $cap"
            cmd=(aircrack-ng -w -)
            ask bssid "BSSID (blank = auto)"
            if [[ -n $bssid ]]; then cmd+=(-b "$bssid"); fi
            cmd+=("$cap")
            ;;
        4)
            needcmd ffuf; tool=ffuf
            local url=''
            ask url "Target URL (use FUZZ, e.g. https://site/FUZZ)"
            [[ -n $url ]] || die "URL required"
            cmd=(ffuf -w - -u "$url")
            ask extra "Extra ffuf args (e.g. -mc 200 -fs 0)"
            if [[ -n $extra ]]; then local -a ex=(); read -ra ex <<<"$extra"; cmd+=("${ex[@]}"); fi
            ;;
        5)
            # EXACT gobuster construction you supplied
            needcmd gobuster; tool=gobuster
            local url='' gm=''
            ask url "Target URL"
            [[ -n $url ]] || die "URL required"
            ask gm "Mode (dir/dns/vhost/fuzz)" "dir"
            if [[ "$gm" == "dns" ]]; then
                cmd=(gobuster dns -do "$url" -w -)
            else
                cmd=(gobuster "$gm" -u "$url" -w -)
            fi
            ask extra "Extra gobuster args (blank = none)"
            if [[ -n $extra ]]; then local -a ex=(); read -ra ex <<<"$extra"; cmd+=("${ex[@]}"); fi
            ;;
        6)
            # EXACT hydra construction you supplied
            needcmd hydra; tool=hydra; needsfile=1; fileflag=-P
            local target='' svc='' svcarg='' usermode='' userval='' port=''
            ask target "Target (IP/host)"
            [[ -n $target ]] || die "target required"
            ask svc "Service module (ssh/ftp/rdp/smb/mysql/http-post-form...)"
            [[ -n $svc ]] || die "service required"
            if [[ $svc == *http*form* ]]; then
                ask svcarg "Form/module string (e.g. \"/login.php:user=^USER^&pass=^PASS^:Fail\")"
                [[ -n $svcarg ]] || die "module string required for $svc"
            else
                ask svcarg "Optional module arg after service (blank = none)" ""
            fi
            ask usermode "User input: [1] single (-l) or [2] wordlist (-L)" "2"
            ask userval "Username or path to username wordlist"
            [[ -n $userval ]] || die "username or wordlist required"
            if [[ $usermode == "2" ]]; then
                [[ -f $userval ]] || die "username wordlist not found: $userval"
            fi
            ask port "Port (blank = default, e.g. 8022 Termux / 3389 RDP / 21 FTP)" ""

            cmd=(hydra)
            if [[ $usermode == "2" ]]; then
                cmd+=(-L "$userval")
            else
                cmd+=(-l "$userval")
            fi
            if [[ -n $port ]]; then
                cmd+=(-s "$port")
            fi
            cmd+=("$target" "$svc")
            if [[ -n $svcarg ]]; then
                cmd+=("$svcarg")
            fi

            ask extra "Extra hydra flags (blank = none, e.g. -t 4 -W 1 -f)" "-t 4"
            if [[ -n $extra ]]; then
                local -a ex=()
                read -ra ex <<<"$extra"
                cmd+=("${ex[@]}")
            fi
            ;;
        7)
            tool=custom
            local rawcmd=''
            printf 'Enter the full command. Put the literal word PIPE where the wordlist goes.\n'
            printf 'Example: aircrack-ng capture.cap -w PIPE\n'
            printf 'Example: hashcat -m 0 hash.txt PIPE\n'
            ask rawcmd "Command"
            [[ -n $rawcmd ]] || die "command required"
            CUSTOM_CMD=$rawcmd
            if [[ $rawcmd == *PIPE* ]]; then
                ask stdintok "What should PIPE be replaced with (stdin flag/sign for the tool, e.g. - , --stdin, -w -)" "-"
                [[ -n $stdintok ]] || die "replacement token required"
            fi
            if [[ $rawcmd == *hydra* || $rawcmd == *john* ]]; then
                needsfile=1
            fi
            ;;
        *) die "invalid tool" ;;
    esac

    printf '\n'
    box "$BLU" "Now choose the generator to stream into $tool" \
        "  1) default word + wordlist/name/word" \
        "  2) alphanumeric combination" \
        "  3) pattern match" \
        "  4) password profiler"
    local m=''
    ask m "Generator [1-4]"
    case $m in
        1) gen=mix;      collectmix ;;
        2) gen=brute;    collectbrute ;;
        3) gen=pattern;  collectpattern ;;
        4) gen=profiler; collectprofiler ;;
        *) die "invalid generator" ;;
    esac

    local save=''
    ask save "Also save a copy to file (blank = no)"
    if [[ -n $save ]]; then guardoverwrite "$save"; fi

    if [[ $tool == custom ]]; then
        printf '\n[+] Custom command template: %s\n' "${CUSTOM_CMD//PIPE/$stdintok}"
    else
        printf '\n[+] Command: %s\n' "${cmd[*]}"
    fi

    if (( needsfile )) || [[ $tool == hydra ]]; then
        warn "$tool works best with a file — using batched temp files (HYDRA_BATCH=$HYDRA_BATCH)"
    else
        note "streaming in batches of $BATCHSIZE lines"
    fi
    confirm "Start?" || { note "aborted"; return 0; }

    local rc=0
    set +e
    set +o pipefail

    if [[ $tool == hydra ]]; then
        local offset=0
        local batchnum=1
        local tmpf="$WORKDIR/hydra_batch.txt"

        while true; do
            note "Generating hydra batch #$batchnum (offset $offset, size up to $HYDRA_BATCH)..."
            rm -f "$tmpf"
            case $gen in
                mix)      streammix     "$offset" "$HYDRA_BATCH" > "$tmpf" ;;
                brute)    streambrute   "$offset" "$HYDRA_BATCH" > "$tmpf" ;;
                pattern)  streampattern "$offset" "$HYDRA_BATCH" > "$tmpf" ;;
                profiler) streamprofiler "$offset" "$HYDRA_BATCH" > "$tmpf" ;;
            esac

            local lines
            lines=$(wc -l < "$tmpf" 2>/dev/null || echo 0)
            if (( lines == 0 )); then
                note "No more candidates — finished all batches"
                break
            fi
            note "Batch has $lines lines — launching hydra..."

            if [[ -n $save ]]; then
                cat "$tmpf" >> "$save"
            fi

            "${cmd[@]}" "$fileflag" "$tmpf"
            rc=$?

            if (( rc == 0 )); then
                note "hydra exited 0 on this batch"
            else
                warn "hydra exited with status $rc — will try next batch / restart"
            fi

            offset=$(( offset + lines ))
            batchnum=$(( batchnum + 1 ))
            rm -f "$tmpf"
            sleep 1
        done

    else
        if (( needsfile )); then
            local tmpf="$WORKDIR/stream.txt"
            "stream$gen" 0 0 > "$tmpf"
            if [[ -n $save ]]; then cp -- "$tmpf" "$save"; fi

            if [[ $tool == custom ]]; then
                local finalcmd=${CUSTOM_CMD//PIPE/$tmpf}
                note "Running: $finalcmd"
                eval "$finalcmd"
                rc=$?
            else
                "${cmd[@]}" "$fileflag" "$tmpf"
                rc=$?
            fi
        elif [[ -n $save ]]; then
            if [[ $tool == custom ]]; then
                local finalcmd=${CUSTOM_CMD//PIPE/$stdintok}
                "stream$gen" 0 0 | tee "$save" | eval "$finalcmd"
                rc=${PIPESTATUS[2]}
            else
                "stream$gen" 0 0 | tee "$save" | "${cmd[@]}"
                rc=${PIPESTATUS[2]}
            fi
        else
            if [[ $tool == custom ]]; then
                local finalcmd=${CUSTOM_CMD//PIPE/$stdintok}
                "stream$gen" 0 0 | eval "$finalcmd"
                rc=${PIPESTATUS[1]}
            else
                "stream$gen" 0 0 | "${cmd[@]}"
                rc=${PIPESTATUS[1]}
            fi
        fi
    fi

    set -o pipefail
    set -e

    # hashcat: show the actual cracked password, not the keyspace it walked
    if [[ $tool == hashcat ]]; then
        printf '\n'
        if [[ -s $hashout ]]; then
            printf "${GRN}${BOLD}══════════════════════════════════════════════════════════${RESET}\n"
            printf "${GRN}${BOLD} CRACKED — recovered password(s)${RESET}\n"
            printf "${GRN}${BOLD}══════════════════════════════════════════════════════════${RESET}\n"
            cat "$hashout"
            printf "${GRN}${BOLD}══════════════════════════════════════════════════════════${RESET}\n"
        else
            local shown=''
            shown=$(hashcat -m "$hm" "$hf" --show 2>/dev/null || true)
            if [[ -n $shown ]]; then
                note "already cracked earlier (from potfile):"
                printf '%s\n' "$shown"
            else
                note "no hashes cracked in this run"
            fi
        fi
    fi

    if (( rc == 0 )); then
        note "tool exited cleanly"
    else
        warn "tool exited with status $rc"
    fi
}

# ─────────────────────────────────────────────────────────────
# MODE 6 — strong random password generator
# ─────────────────────────────────────────────────────────────

modestrong() {
    printf '\n'
    box "$WHT" "[MODE 6] Create a strong password"
    local length=''
    ask length "Desired length" "16"
    [[ $length =~ ^[0-9]+$ ]] || die "length must be numeric"
    (( length >= 4 && length <= 128 )) || die "length must be between 4 and 128"

    local usespecials=0
    if confirm "Include special characters?"; then
        usespecials=1
    fi

    local count=''
    ask count "How many passwords to generate?" "5"
    [[ $count =~ ^[0-9]+$ ]] || die "count must be numeric"
    (( count >= 1 && count <= 1000 )) || die "count must be between 1 and 1000"

    local out=''
    ask out "Output file (blank = print to screen only)" ""
    if [[ -n $out ]]; then
        guardoverwrite "$out"
    fi

    note "generating $count password(s) of length $length..."

    local result
    if (( usespecials )); then
        result=$(python3 -c '
import secrets, string, sys
length = int(sys.argv[1])
count = int(sys.argv[2])
alphabet = string.ascii_letters + string.digits + "!@#$%^&*()-_=+[]{}|;:,.<>?"
for _ in range(count):
    print("".join(secrets.choice(alphabet) for _ in range(length)))
' "$length" "$count")
    else
        result=$(python3 -c '
import secrets, string, sys
length = int(sys.argv[1])
count = int(sys.argv[2])
alphabet = string.ascii_letters + string.digits
for _ in range(count):
    print("".join(secrets.choice(alphabet) for _ in range(length)))
' "$length" "$count")
    fi

    if [[ -n $out ]]; then
        printf '%s\n' "$result" > "$out"
        report "$out"
        printf '\nGenerated passwords:\n%s\n' "$result"
    else
        printf '\nGenerated passwords:\n%s\n' "$result"
    fi
}

# ─────────────────────────────────────────────────────────────
# BUY ME A COFFEE
# ─────────────────────────────────────────────────────────────

buymeacoffee() {
    printf '\n'
    usage
    printf '\n'
    box "$YEL" "Enjoying KRACK? Buy me a coffee ☕" \
        "https://fortunethony260-dotcom.github.io/KRACK-DONATIONS/"
    printf '\n'
}

# ─────────────────────────────────────────────────────────────
# DISPATCH
# ─────────────────────────────────────────────────────────────

dispatch() {
    case $1 in
        1) modemix ;;
        2) modebrute ;;
        3) modepattern ;;
        4) modeprofiler ;;
        5) modepipe ;;
        6) modestrong ;;
        *) die "invalid mode: $1" ;;
    esac
}

main() {
    local MODE=''
    while (( $# )); do
        case $1 in
            -m|--mode) [[ -n ${2-} ]] || die "-m needs a value"; MODE=$2; shift 2 ;;
            -h|--help) usage; exit 0 ;;
            *) die "unknown arg: $1" ;;
        esac
    done

    checkdeps
    printheader
    print_random_quote

    if [[ -n $MODE ]]; then
        dispatch "$MODE"
        return
    fi

    local c=''
    while true; do
        printf '\n'
        printf "${RED}${BOLD}╔══════════════════════════════════════════════════════════╗${RESET}\n"
        printf "${RED}║${RESET}  1) Default word + wordlist                              ${RED}║${RESET}\n"
        printf "${RED}║${RESET}  2) Alphanumeric combination                             ${RED}║${RESET}\n"
        printf "${RED}║${RESET}  3) Pattern match                                        ${RED}║${RESET}\n"
        printf "${RED}║${RESET}  4) Password profiler                                    ${RED}║${RESET}\n"
        printf "${RED}║${RESET}  5) Pipe into tool                                       ${RED}║${RESET}\n"
        printf "${RED}║${RESET}  6) Create a strong password                             ${RED}║${RESET}\n"
        printf "${RED}║${RESET}  7) Buy me a coffee ☕                                    ${RED}║${RESET}\n"
        printf "${RED}║${RESET}  8) Exit                                                 ${RED}║${RESET}\n"
        printf "${RED}${BOLD}╚══════════════════════════════════════════════════════════╝${RESET}\n"
        ask c "Select [1-8]"
        case $c in
            1|2|3|4|5|6) dispatch "$c" ;;
            7) buymeacoffee ;;
            8|q|Q) note "bye"; break ;;
            *) warn "invalid choice" ;;
        esac
    done
}



main "$@"
