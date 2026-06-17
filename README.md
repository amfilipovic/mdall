# mdall

## Overview

`mdall` is a Zsh function that batch-converts documents to Markdown using [markitdown](https://github.com/microsoft/markitdown). It processes single files, directories, or mixed targets, recursively or flat, with support for parallel workers, skip logic, dry-run mode, custom ignore patterns, and structured logging. Output files are written alongside the source files or into a separate directory that mirrors the original structure.

## Files

1. `mdall.zsh`: The main script containing all logic, tab completion, and the built-in help reference.

## Dependencies

- **Zsh** 5.x (ships with macOS)
- **markitdown**: The underlying conversion engine. Install with:

  ```sh
  pip install markitdown
  ```

## Installation

Source `mdall.zsh` from your `.zshrc` or your Zsh custom directory:

```zsh
source ~/.zsh_custom/mdall.zsh
```

Tab completion is registered automatically via `compdef`. If you use a completion framework (e.g., Oh My Zsh), make sure `compinit` is initialized before sourcing.

## Usage

```text
mdall [options] [files or directories...]
```

If no target is given, the current directory is used.

### Options

| Option | Description |
| --- | --- |
| `-r, --recursive` | Recursively search subdirectories |
| `-o, --output DIR` | Write output to a separate directory (preserves structure) |
| `-f, --force` | Overwrite existing `.md` files |
| `-t, --timestamp` | Append a timestamp to output filenames |
| `-q, --quiet` | Suppress per-file output; show only the summary |
| `-j, --jobs N` | Run N parallel workers (default: 1) |
| `--dry-run` | Preview what would be converted without writing any files |
| `--ext LIST` | Append comma-separated extensions to the default list |
| `--exclude-ext LIST` | Remove specific extensions from the default list |
| `--no-default-ext` | Clear the default extension list entirely |
| `--ignore LIST` | Add comma-separated glob ignore patterns |
| `--log FILE` | Log all actions to a file (must be `.log` or `.txt`) |
| `--version` | Print version and exit |
| `-h, --help` | Show help |

### Default extensions

`pdf docx pptx xlsx html htm csv rtf odt txt msg eml json xml`

Override entirely by setting the `MDALL_DEFAULT_EXTS` environment variable (comma-separated).

### Examples

Convert all documents in the current directory:

```sh
mdall
```

Recursively convert a folder, output to a separate directory:

```sh
mdall -r ./reports -o ./reports-md
```

Convert only EPUB and MOBI files (cleared defaults, custom list):

```sh
mdall --no-default-ext --ext epub,mobi ./books
```

Remove `.txt` and `.csv` from the default list:

```sh
mdall --exclude-ext txt,csv ./data
```

Parallel conversion with quiet output and a log:

```sh
mdall -r -j 8 -q --log conversion.log ./archive
```

Dry-run to preview what would be processed:

```sh
mdall -r --dry-run ./documents
```

## Output

**Per-file lines** (suppressed with `-q`):

- Blue `→ Processing [3/47]: filename`: file is being converted
- Green `✓ Done`: conversion succeeded
- Yellow `→ Skipped`: file already has an up-to-date `.md` counterpart, or exists and `-f` was not passed
- Red `✗ Failed` / `Output empty`: conversion failed or produced no content

**Summary** (always printed):

```text
=== Summary ===
  Processed: 42
  Skipped:   3
  Failed:    2
  Time:      18s
```

The exit code is `0` on a clean run and `1` if any files failed, making it safe to use in scripts.

**Output file naming**: `.md` is appended to the original filename (e.g., `report.pdf` → `report.pdf.md`). With `-o DIR`, the same naming convention applies inside the output directory while preserving the source directory structure.

## Notes

- When using `-j` (parallel mode), per-file output lines may be interleaved. Use `-q` alongside `-j` for clean terminal output.
- Writing to `--log` in parallel mode uses concurrent appends. This is practically safe on macOS (APFS), but the line order in the log file is not guaranteed.
- Ignore patterns use Zsh's glob syntax. The `**` wildcard matches across path separators (e.g., `**/node_modules/**`).
- `--ignore` and `--ext` can each be passed multiple times; patterns and extensions are cumulative across calls.

## Contributions

Contributions are welcome! Feel free to submit issues or pull requests to improve the tool.
