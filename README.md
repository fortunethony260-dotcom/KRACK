# KRACK — Wordlist & Password Toolkit

KRACK is a Bash-based toolkit for building wordlists, generating character combinations, creating pattern-based lists, collecting user-provided profile terms, streaming generated entries into compatible tools, and creating random strong passwords.

Use KRACK only for systems, accounts, files, and security tests that you own or have clear permission to assess. Mode 5 can pass generated data to external security tools; choosing a tool does not give you permission to test a system.

## Contents

- [Requirements](#requirements)
- [Folder layout](#folder-layout)
- [Installation](#installation)
- [Starting KRACK](#starting-krack)
- [Main menu](#main-menu)
- [Mode 1 — Default Word + Wordlist Mixer](#mode-1--default-word--wordlist-mixer)
- [Mode 2 — Alphanumeric Combination Generator](#mode-2--alphanumeric-combination-generator)
- [Mode 3 — Pattern Match Generator](#mode-3--pattern-match-generator)
- [Mode 4 — Password Profiler](#mode-4--password-profiler)
- [Mode 5 — Pipe Wordlist into a Tool](#mode-5--pipe-wordlist-into-a-tool)
- [Mode 6 — Strong Password Generator](#mode-6--strong-password-generator)
- [Output files and streaming](#output-files-and-streaming)
- [Environment settings](#environment-settings)
- [Troubleshooting](#troubleshooting)

## Requirements

KRACK's main runtime checks these commands:

- Bash
- Python 3
- `awk`
- `numfmt`
- `mktemp`
- `shuf`

Kali normally includes most of the standard command-line utilities. To install the common requirements on Kali:

```bash
sudo apt update
sudo apt install bash python3 gawk coreutils util-linux unzip
```

`unzip` is only needed when you want the installer to extract the dictionary archive.

### Optional packages and tools

- **Mode 1 name generator:** KRACK can use the Python modules `faker`, `names`, and `mimesis`. When you select the name-generator source, KRACK checks for them in a private virtual environment and asks before installing anything.
- **Startup decorations:** `figlet` and `boxes` are optional. KRACK still works without them.
- **Mode 5 integrations:** install the external program you select: Hashcat, John the Ripper, Aircrack-ng, FFUF, Gobuster, or Hydra. KRACK checks whether the chosen command is available.

## Folder layout

Keep `KRACK.sh` and the dictionary folder beside each other:

```text
KRACK/
├── KRACK.sh
├── setup.sh
├── KRACK_DICTIONARY.zip       # optional, used for extraction
└── KRACK_DICTIONARY/
    ├── english_words.txt
    ├── igbo_words.txt
    ├── yoruba_words.txt
    ├── hausa_words.txt
    └── ...
```

Every language file must end with:

```text
_words.txt
```

Examples include `english_words.txt`, `igbo_words.txt`, and `yoruba_words.txt`.

KRACK searches for language files in this order:

1. `KRACK_DICTIONARY/`
2. `wordlists/`
3. `wordlist/`
4. `all/`
5. The same folder as `KRACK.sh`

The language files should be directly inside one of those folders. KRACK reads UTF-8 text. If a line contains a tab, it uses the text before the first tab as the word. It also removes a leading `*` marker.

## Installation

### 1. Put the files in one folder

Create the folder and place the corrected script, installer, and dictionary archive or extracted dictionary inside it:

```bash
mkdir -p ~/KRACK
```

Save the corrected script as `KRACK.sh` inside `~/KRACK`. Keep your extracted `KRACK_DICTIONARY/` folder there too.

Before replacing an older copy, make a backup:

```bash
cd ~/KRACK
cp KRACK.sh KRACK.sh.bak
```

### 2. Run the installer

Place `setup.sh` beside `KRACK.sh`, then run:

```bash
cd ~/KRACK
chmod +x setup.sh
./setup.sh
```

The installer:

1. Extracts a recognised dictionary ZIP if one is present.
2. Checks for language files matching `*_words.txt`.
3. Adds the executable permission to the real `KRACK.sh` file.
4. Creates a lowercase `krack` command in `~/.local/bin`.
5. Adds `~/.local/bin` to common shell startup files, without adding duplicate KRACK entries.

It does not install Python packages or external security tools without asking.

### 3. Reload your shell

For Zsh:

```bash
source ~/.zshrc
```

For Bash:

```bash
source ~/.bashrc
```

Check the installation:

```bash
ls -l ~/KRACK/KRACK.sh
command -v krack
krack --help
```

The command should be lowercase: `krack`.

### Run without the global command

You can always run KRACK directly from its folder:

```bash
cd ~/KRACK
bash KRACK.sh
```

## Starting KRACK

Open the menu:

```bash
krack
```

Show help:

```bash
krack --help
```

Start a mode directly:

```bash
krack --mode 1
krack -m 2
krack --mode 6
```

The supported command-line options are:

| Option | Meaning |
|---|---|
| `-h`, `--help` | Show the help text |
| `-m N`, `--mode N` | Start mode 1–6 directly |

The modes still ask their normal questions after they start. There are no command-line switches for every individual submenu choice.

## Main menu

| Number | Menu item |
|---:|---|
| 1 | Default word + wordlist |
| 2 | Alphanumeric combination |
| 3 | Pattern match |
| 4 | Password profiler |
| 5 | Pipe into tool |
| 6 | Create a strong password |
| 7 | Buy me a coffee — displays the project support link |
| 8 | Exit |

The startup screen also displays the KRACK logo, a rotating text banner, and a random password/security-themed message. `figlet` and `boxes` add optional effects when installed.

## Mode 1 — Default Word + Wordlist Mixer

**Purpose:** Combine one base word with entries from another source. KRACK creates both base-plus-word and word-plus-base arrangements.

### Step 1: Enter the base word

KRACK asks for a default word, such as a name or chosen word. It cannot be blank.

### Step 2: Choose the word source

| Choice | Source | What happens |
|---:|---|---|
| 1 | Wordlist file | Enter the path to a text file on your device. |
| 2 | Name generator | Enter how many unique names to generate. KRACK checks its optional Python name modules. |
| 3 | Language dictionary | Choose a language from the detected `*_words.txt` files. |

When you choose **Language dictionary**, the language picker displays numbered entries in a boxed grid. Each column contains up to 15 choices: 1–15 beside 16–30, then 31–45 beside 46–60, and so on. Enter the number shown beside the language.

### Step 3: Choose how to read a language file

This submenu appears only when source 3 is selected:

| Choice | Method |
|---:|---|
| 1 | First N entries from the file. The menu labels this alphabetical order; the actual order follows the file, so keep the file sorted if strict alphabetical order is required. |
| 2 | N random unique entries |
| 3 | Entries beginning with one character or within a character range, such as `a-z`. Enter `all` to use every matching entry. |

### Step 4: Choose the optional variations

KRACK asks these questions separately:

- **Mix with numbers:** add numbers from a range. Enter one maximum number (for example `99`) or a range such as `0-999`.
- **Mix numbers between letters:** when enabled, numbers are inserted at positions throughout the combined text. When disabled, the number variants are placed at the beginning or end of the relevant words.
- **Add special characters:** enable or disable punctuation variants.
- **Mix special characters between letters:** when enabled, punctuation can be inserted at each position. Otherwise, punctuation is used as a separator between the base word and the dictionary word.
- **Leet-speak:** create numeric substitutions as separate variants.
- **Upper/lowercase mixing:** either allow case variations or keep the output in plain lowercase.

### Step 5: Save the result

Enter an output filename. The default is:

```text
mixedwordlist.txt
```

If the file already exists, KRACK asks before overwriting it. When generation finishes, KRACK reports the number of lines and the file size.

## Mode 2 — Alphanumeric Combination Generator

**Purpose:** Generate every possible string for a chosen character set and length range.

### Step 1: Choose a character set

| Choice | Character set |
|---:|---|
| 1 | Letters and digits |
| 2 | Letters, digits, and KRACK's special-character set |
| 3 | A custom character set that you type |

### Step 2: Add another alphabet (optional)

KRACK asks whether you want to add characters from another language or writing system. The submenu offers 16 character sets:

1. Igbo
2. Yoruba
3. Akan / Twi
4. Ewe
5. Hausa
6. Vietnamese
7. Turkish
8. Polish
9. Czech
10. Greek
11. Russian / Cyrillic
12. Arabic
13. Hebrew
14. Common Chinese characters
15. Korean Hangul
16. Japanese Hiragana

The selected characters are added to the current character set.

### Step 3: Set the length range

Enter a minimum and maximum length. The minimum must be at least 1 and cannot be greater than the maximum.

For maximum lengths above 12, KRACK displays a warning and asks you to confirm.

### Step 4: Review the estimate

Before generation, KRACK displays:

- Character-set size
- Minimum and maximum length
- Estimated number of combinations
- Approximate output size

Confirm to continue. The default output filename is:

```text
bruteforce.txt
```

This mode can create very large files. Start with a small character set and short lengths when testing.

## Mode 3 — Pattern Match Generator

**Purpose:** Build entries from a pattern that mixes special markers, replacement text, and literal characters.

### Pattern markers

| Marker | Meaning |
|---|---|
| `@` | A lowercase letter (`a-z`) |
| `,` | An uppercase letter (`A-Z`) |
| `%` | A digit (`0-9`) |
| `^` | A character from KRACK's common-symbol set |
| `-` | A substitution slot; KRACK asks what should replace it |
| `.` | A generated alphanumeric-and-special-character section; KRACK asks for its length |
| Any other character | Used literally |

Examples shown by the program:

```text
@@%%       two lowercase letters followed by two digits
boy%%%%    the literal text "boy" followed by four digits
```

### The `-` substitution submenu

For every `-` in the pattern, KRACK asks you to choose a replacement source:

| Choice | Source |
|---:|---|
| 1 | Type replacement text |
| 2 | Use a language dictionary |
| 3 | Use a wordlist file from your device |

When choice 2 is selected, choose a language in the language grid. Then choose:

- **Pick at random:** enter how many random words to use.
- **Alphabetical range:** enter a starting character or range, then a count or `all`.

Each `-` gets its own replacement prompt and word pool.

### The `.` length prompt

For every dot marker, KRACK asks for a length. Each dot represents every possible combination of that length from the letters, digits, and special characters in the Mode 2 character set.

There is no maximum dot length. Larger values can increase the output dramatically.

### Final pattern settings

KRACK asks for minimum and maximum pattern lengths (measured as pattern atoms), then asks whether to skip upper/lowercase expansion.

The default output filename is:

```text
patternwordlist.txt
```

Unicode pattern characters are handled as characters rather than being split into individual UTF-8 bytes.

## Mode 4 — Password Profiler

**Purpose:** Build a list from information that the operator enters, plus optional dictionary words. Use this only for an authorised audit or test; do not enter another person's private information without permission.

### Step 1: Enter profile fields

Press Enter to skip any field you do not want to use.

- First name
- Last name
- Nickname
- Birthdate (`DDMMYYYY`)
- Partner name
- Pet name
- Company or workplace
- Favourite team or band
- Phone number

When a birthdate is entered in `DDMMYYYY` format, KRACK also creates common rearrangements and date parts, such as `MMDDYYYY`, `YYYYMMDD`, `DDMMYY`, day, month, and year.

### Step 2: Add custom keywords

| Choice | Source |
|---:|---|
| 1 | Type comma-separated keywords |
| 2 | Add words from a language dictionary |
| 3 | Read words from a wordlist file |

For choice 2, choose a language and then choose how to read it:

- First N entries
- N random entries
- Alphabetical character range, with a count or `all`

### Step 3: Configure special characters and case

- **Special characters:** enable or disable punctuation variants for each token.
- **Between letters:** when special characters are enabled, choose whether they may also be inserted between letters, not only appended.
- **Upper/lowercase mixing:** enable variations or keep output in lowercase.

KRACK creates individual token variations, date and number forms, two-token combinations, and selected three-token combinations. More input tokens and enabled variations can greatly increase output size.

The default output filename is:

```text
cuppwordlist.txt
```

## Mode 5 — Pipe Wordlist into a Tool

**Purpose:** Send generated output to a selected local tool instead of first saving a complete wordlist manually. Use only in authorised environments.

### Step 1: Select a tool

| Choice | Tool | Information requested |
|---:|---|---|
| 1 | Hashcat | Hash file, Hashcat mode, optional extra arguments |
| 2 | John the Ripper | Hash file and optional format |
| 3 | Aircrack-ng | Capture file and optional BSSID |
| 4 | FFUF | URL containing `FUZZ` and optional extra arguments |
| 5 | Gobuster | Target URL, mode (`dir`, `dns`, `vhost`, or `fuzz`), and optional extra arguments |
| 6 | Hydra | Target, service, optional service/module argument, username or username file, optional port, and extra flags |
| 7 | Custom command | Your command with the literal word `PIPE` marking where the generated input belongs |

KRACK checks whether the selected external program is installed. If it is not found, it stops with a message naming the missing command.

For a custom command, KRACK asks what text should replace `PIPE` when the command uses standard input. A custom command that needs a file can be handled through the file-based path.

### Step 2: Choose a generator

Mode 5 can stream output from these generators:

1. Default word + wordlist/name/word mixer (Mode 1)
2. Alphanumeric combination generator (Mode 2)
3. Pattern match generator (Mode 3)
4. Password profiler (Mode 4)

The selected generator opens its usual prompts.

### Step 3: Optional save copy and confirmation

You may enter a filename to keep a copy of the generated output, or press Enter to skip saving. KRACK then displays the command or custom command template and asks for confirmation before running it.

Most selected tools receive a stream in batches controlled by `BATCHSIZE`. Hydra uses temporary batch files controlled by `HYDRA_BATCH`.

The custom-command option executes the command you enter. Only use commands you understand and trust. External tools were not exercised against remote targets during this code check.

## Mode 6 — Strong Password Generator

**Purpose:** Create random passwords using Python's `secrets` module.

KRACK asks for:

1. **Desired length:** from 4 to 128 characters (default 16).
2. **Special characters:** include or exclude the supported punctuation set.
3. **Number of passwords:** from 1 to 1,000 (default 5).
4. **Output file:** enter a filename to save the results, or press Enter to display them only.

The default output filename is not forced; the default action is screen-only. When a file is selected, KRACK asks before overwriting an existing file and then reports its line count and size.

## Output files and streaming

Default filenames:

| Mode | Default filename |
|---|---|
| 1 | `mixedwordlist.txt` |
| 2 | `bruteforce.txt` |
| 3 | `patternwordlist.txt` |
| 4 | `cuppwordlist.txt` |
| 5 | Optional save filename |
| 6 | Screen only unless you enter a filename |

The output file is created in the current working directory unless you enter a different path.

KRACK uses temporary working storage for intermediate files and removes that temporary directory when it exits. Streaming modes can process output in batches rather than keeping the entire result in memory.

## Environment settings

Set these variables before starting KRACK to change the defaults:

| Variable | Default | Purpose |
|---|---:|---|
| `BATCHSIZE` | `1000` | Number of generated lines held in each stream batch |
| `HYDRA_BATCH` | `40000000` | Maximum number of entries requested for each Hydra temporary batch |
| `CASE_MAX` | `64` | Maximum number of alphabetic characters expanded through full upper/lowercase combinations |
| `MAXWORDLEN` | `20` | Maximum length of words read from language dictionaries; set to `0` to disable this limit |
| `DICTFILE` | `/usr/share/dict/words` | Legacy dictionary-file setting; the current language menus read `*_words.txt` files instead |

Examples:

```bash
BATCHSIZE=500 CASE_MAX=16 krack
MAXWORDLEN=0 krack
HYDRA_BATCH=100000 krack --mode 5
```

Large values can make generation much slower or create very large files. A lower `CASE_MAX` reduces full case expansion for long entries.

## Troubleshooting

### `krack: command not found`

Reload your shell configuration:

```bash
source ~/.zshrc
```

If you use Bash:

```bash
source ~/.bashrc
```

Check that this folder is in your PATH:

```bash
echo "$PATH"
ls -l ~/.local/bin/krack
```

### KRACK cannot find language files

Check that the language files are directly inside `KRACK_DICTIONARY/` and that their names end with `_words.txt`:

```bash
find ~/KRACK/KRACK_DICTIONARY -maxdepth 1 -type f -name '*_words.txt'
```

If your files are in another folder, KRACK also checks `wordlists/`, `wordlist/`, `all/`, and the folder containing `KRACK.sh`.

### A Mode 1 name generator module is missing

Select the name-generator source again and approve the installation prompt. If virtual-environment creation fails, install the Kali package that provides Python venv support:

```bash
sudo apt install python3-venv
```

### The output is too large

Use fewer source words, shorter lengths, a smaller character set, or a smaller character range. Consider lowering `CASE_MAX` and keeping `MAXWORDLEN` at its default.

### Mode 5 says a tool is missing

Install the selected tool and make sure its command is available in your PATH. For example, `command -v hydra` checks whether Hydra can be found.

## Test notes

The revised script was checked with:

- Bash syntax validation
- Compilation checks for the embedded Python code
- Main menu, help, and exit
- Small local test runs of Modes 1–4 and Mode 6
- Mode 5 streaming using a harmless local `cat` command
- Multilingual dictionary discovery, including a symlinked `wordlists/` folder
- The 15-item language grid with more than 30 sample language files
- Unicode pattern and character-set samples
- Partial stream batches and Mode 4 special-character settings

Hashcat, John, Aircrack-ng, FFUF, Gobuster, and Hydra were not run against any target during these tests.
