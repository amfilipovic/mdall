_MDALL_VERSION="1.0"

mdall() {
    emulate -L zsh
    setopt extended_glob nullglob

    if [[ "$1" == "-h" || "$1" == "--help" ]]; then
        _mdall_help
        return 0
    fi

    if [[ "$1" == "--version" ]]; then
        print "mdall $_MDALL_VERSION"
        return 0
    fi

    if ! (( $+commands[markitdown] )); then
        print -P "%F{red}Error:%f Command 'markitdown' not found." >&2
        return 1
    fi

    local recursive=0 dry_run=0 force=0 use_timestamp=0 quiet=0
    local logfile="" output_dir="" jobs=1
    local -a exts targets user_ignores

    local -a default_ignores=(
        '**/node_modules/**' '**/.git/**' '**/.svn/**'
        '**/venv/**' '**/.venv/**' '**/__pycache__/**'
        '**/.pytest_cache/**' '**/dist/**' '**/build/**'
        '**/.idea/**' '**/.vscode/**'
        '**/.DS_Store' '**/.DS_Store?' '**/.Spotlight-V100/**'
        '**/.Trashes/**' '**/*~' '**/*.swp' '**/*.tmp'
        '**/*.log' '**/*.bak' '**/*.icloud' '**/._*' '**/.AppleDouble/**'
    )

    if [[ -n "$MDALL_DEFAULT_EXTS" ]]; then
        exts=( ${(s:,:)MDALL_DEFAULT_EXTS} )
    else
        exts=( pdf docx pptx xlsx html htm csv rtf odt txt msg eml json xml )
    fi

    while [[ $# -gt 0 ]]; do
        case "$1" in
            -r|--recursive)   recursive=1 ;;
            --dry-run)        dry_run=1 ;;
            -f|--force)       force=1 ;;
            -t|--timestamp)   use_timestamp=1 ;;
            -q|--quiet)       quiet=1 ;;
            --no-default-ext) exts=() ;;
            -o|--output)      shift; output_dir="$1" ;;
            --ext)            shift; exts+=( ${(s:,:)1} ) ;;
            --exclude-ext)
                shift
                local -a _excl=( ${(s:,:)1} )
                exts=( ${exts:|_excl} )
                ;;
            --ignore)         shift; user_ignores+=( ${(s:,:)1} ) ;;
            -j|--jobs)
                shift
                if [[ ! "$1" =~ '^[1-9][0-9]*$' ]]; then
                    print -P "%F{red}Error:%f --jobs requires a positive integer (got: $1)." >&2
                    return 1
                fi
                jobs=$1
                ;;
            --log)
                shift
                if [[ -z "$1" || "$1" == -* ]]; then
                    print -P "%F{red}Error:%f Missing file name after --log." >&2
                    return 1
                fi
                local lext="${1:e:l}"
                if [[ "$lext" != "log" && "$lext" != "txt" ]]; then
                    print -P "%F{red}Error:%f Log file must be .log or .txt (you provided: $1)." >&2
                    return 1
                fi
                logfile="$1"
                ;;
            -*) print -P "%F{red}Error:%f Unknown option: $1" >&2; return 1 ;;
            *)  targets+=( "$1" ) ;;
        esac
        shift
    done

    [[ ${#targets[@]} -eq 0 ]] && targets=( "." )

    local -a ignores=( "${default_ignores[@]}" "${user_ignores[@]}" )

    if [[ -n "$output_dir" ]]; then
        mkdir -p "$output_dir" || return 1
    fi

    local ts=""
    (( use_timestamp )) && ts="_$(date +%Y%m%d-%H%M%S)"

    local -a all_files all_roots
    local f root
    for root in "${targets[@]}"; do
        if [[ -f "$root" ]]; then
            if ! _mdall_is_ignored "$root" "${ignores[@]}"; then
                all_files+=("$root")
                all_roots+=("$root")
            fi
        elif [[ -d "$root" ]]; then
            local search_path="$root"
            [[ "$search_path" != */ ]] && search_path="$search_path/"

            local glob_pattern
            if (( recursive )); then
                glob_pattern="${search_path}**/*.(${(j:|:)exts})"
            else
                glob_pattern="${search_path}*.(${(j:|:)exts})"
            fi

            for f in ${~glob_pattern}(N.); do
                if ! _mdall_is_ignored "$f" "${ignores[@]}"; then
                    all_files+=("$f")
                    all_roots+=("$root")
                fi
            done
        else
            print -P "%F{red}Error:%f Not found: $root" >&2
        fi
    done

    local total=${#all_files}
    local processed=0 skipped=0 failed=0
    local start_time=$SECONDS

    local tmpdir=""
    if (( jobs > 1 && total > 0 )); then
        tmpdir=$(mktemp -d) || { print -P "%F{red}Error:%f Cannot create temp dir." >&2; return 1 }
    fi

    local -a pids=()
    local idx
    for (( idx = 1; idx <= total; idx++ )); do
        f="${all_files[$idx]}"
        root="${all_roots[$idx]}"

        if (( jobs > 1 )); then
            _mdall_process_file "$f" "$root" "$ts" "$dry_run" "$force" "$logfile" "$output_dir" "$idx" "$total" &
            pids+=($!)
            if (( ${#pids} >= jobs )); then
                wait $pids[1]
                pids=("${pids[@]:1}")
            fi
        else
            _mdall_process_file "$f" "$root" "$ts" "$dry_run" "$force" "$logfile" "$output_dir" "$idx" "$total"
        fi
    done

    (( ${#pids} > 0 )) && wait "${pids[@]}"

    if [[ -n "$tmpdir" ]]; then
        local rf status
        for rf in "$tmpdir"/*.result(N); do
            status=$(< "$rf")
            case "$status" in
                processed) (( processed++ )) ;;
                skipped)   (( skipped++ )) ;;
                failed)    (( failed++ )) ;;
            esac
        done
        rm -rf "$tmpdir"
    fi

    local elapsed=$(( SECONDS - start_time ))
    print
    print -P "%F{white}=== Summary ===%f"
    print -P "  %F{green}Processed:%f $processed"
    print -P "  %F{yellow}Skipped:%f   $skipped"
    print -P "  %F{red}Failed:%f    $failed"
    print -P "  %F{cyan}Time:%f      ${elapsed}s"

    (( failed > 0 )) && return 1
    return 0
}

_mdall_is_ignored() {
    local file="$1"; shift
    local -a pats=( "$@" )
    for p in "${pats[@]}"; do
        [[ "$file" == $~p ]] && return 0
    done
    return 1
}

_mdall_count() {
    if [[ -n "$tmpdir" ]]; then
        echo "$1" > "$tmpdir/${idx}.result"
    else
        case "$1" in
            processed) (( processed++ )) ;;
            skipped)   (( skipped++ )) ;;
            failed)    (( failed++ )) ;;
        esac
    fi
}

_mdall_process_file() {
    local f="$1"
    local root="$2"
    local ts="$3"
    local dry_run="$4"
    local force="$5"
    local logfile="$6"
    local output_dir="$7"
    local idx="${8:-}"
    local total="${9:-0}"

    local rel_path="${f#$root/}"
    [[ "$rel_path" == "$f" ]] && rel_path="${f:t}"

    local target
    if [[ -n "$output_dir" ]]; then
        local target_dir="$output_dir/${rel_path:h}"
        mkdir -p "$target_dir"
        target="$target_dir/${rel_path:t}${ts}.md"
    else
        target="${f}${ts}.md"
    fi

    local progress=""
    [[ -n "$idx" && "$total" -gt 0 ]] && progress=" [$idx/$total]"

    if [[ -f "$target" ]] && (( force == 0 )); then
        if [[ "$target" -nt "$f" ]]; then
            (( quiet )) || print -P "%F{yellow}→%f Skipped (up to date)$progress: $f"
            [[ -n "$logfile" ]] && echo "[$(date +'%Y-%m-%d %H:%M:%S')] SKIPPED (up to date): $f" >> "$logfile"
        else
            (( quiet )) || print -P "%F{yellow}→%f Skipped (exists, use -f)$progress: $f"
            [[ -n "$logfile" ]] && echo "[$(date +'%Y-%m-%d %H:%M:%S')] SKIPPED (exists): $f" >> "$logfile"
        fi
        _mdall_count skipped
        return
    fi

    if (( dry_run )); then
        (( quiet )) || print -P "%F{cyan}→%f [DRY-RUN]$progress $f → $target"
        [[ -n "$logfile" ]] && echo "[$(date +'%Y-%m-%d %H:%M:%S')] DRY-RUN: $f → $target" >> "$logfile"
        _mdall_count skipped
        return
    fi

    (( quiet )) || print -P "%F{blue}→%f Processing$progress: $f"

    if markitdown "$f" > "$target"; then
        if [[ ! -s "$target" ]]; then
            (( quiet )) || print -P "  %F{red}✗%f Output empty. Deleted: $target"
            [[ -n "$logfile" ]] && echo "[$(date +'%Y-%m-%d %H:%M:%S')] FAILED (empty output): $f" >> "$logfile"
            rm -f "$target"
            _mdall_count failed
        else
            if (( ! quiet )); then
                if [[ -n "$output_dir" ]]; then
                    print -P "  %F{green}✓%f Done → ${target#$output_dir/}"
                else
                    print -P "  %F{green}✓%f Done"
                fi
            fi
            [[ -n "$logfile" ]] && echo "[$(date +'%Y-%m-%d %H:%M:%S')] SUCCESS: $f → $target" >> "$logfile"
            _mdall_count processed
        fi
    else
        (( quiet )) || print -P "  %F{red}✗%f Failed: $f"
        [[ -n "$logfile" ]] && echo "[$(date +'%Y-%m-%d %H:%M:%S')] FAILED: $f" >> "$logfile"
        rm -f "$target"
        _mdall_count failed
    fi
}

_mdall_help() {
    print -P "%F{white}mdall%f - Convert documents to Markdown"
    print
    print -P "%F{yellow}Usage:%f mdall [options] [files or directories...]"
    print
    print -P "%F{yellow}Options:%f"
    print -P "  %F{cyan}-r, --recursive%f        Recursive search"
    print -P "  %F{cyan}-o, --output DIR%f       Output directory (preserves structure)"
    print -P "  %F{cyan}-f, --force%f            Overwrite existing .md files"
    print -P "  %F{cyan}-t, --timestamp%f        Add timestamp to output files"
    print -P "  %F{cyan}-q, --quiet%f            Suppress per-file output, show only summary"
    print -P "  %F{cyan}-j, --jobs N%f           Parallel workers (default: 1)"
    print -P "  %F{cyan}    --dry-run%f          Preview without converting"
    print -P "  %F{cyan}    --ext LIST%f         Append comma-separated extensions to defaults"
    print -P "  %F{cyan}    --exclude-ext LIST%f Remove extensions from defaults"
    print -P "  %F{cyan}    --no-default-ext%f   Clear default extension list"
    print -P "  %F{cyan}    --ignore LIST%f      Additional ignore patterns (comma-separated)"
    print -P "  %F{cyan}    --log FILE%f         Log actions to file (.log or .txt)"
    print -P "  %F{cyan}    --version%f          Print version and exit"
    print -P "  %F{cyan}-h, --help%f             Show this help"
    print
    print -P "%F{yellow}Env:%f"
    print -P "  %F{cyan}MDALL_DEFAULT_EXTS%f  Replace default extension list (comma-separated)"
}

_mdall() {
    _arguments \
        '(-h --help)'{-h,--help}'[Show help]' \
        '(-r --recursive)'{-r,--recursive}'[Recursive directory search]' \
        '(-f --force)'{-f,--force}'[Overwrite existing .md files]' \
        '(-t --timestamp)'{-t,--timestamp}'[Add timestamp to output filenames]' \
        '(-q --quiet)'{-q,--quiet}'[Suppress per-file output, show only summary]' \
        '(-j --jobs)'{-j,--jobs}'[Parallel workers]:count' \
        '--dry-run[Preview without converting]' \
        '(-o --output)'{-o,--output}'[Output directory]:directory:_directories' \
        '--ext[Append extensions to defaults]:extensions (comma-separated)' \
        '--exclude-ext[Remove extensions from defaults]:extensions (comma-separated)' \
        '--no-default-ext[Clear default extension list]' \
        '--ignore[Additional ignore patterns]:patterns (comma-separated)' \
        '--log[Log file]:log file:_files -g "*.log *.txt"' \
        '--version[Print version and exit]' \
        '*:file or directory:_files'
}

compdef _mdall mdall
