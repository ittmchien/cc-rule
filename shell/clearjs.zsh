# clearjs + helper: sourced from ~/.zshrc (stored in the cc-rule repo)

# _clearjs_pick: pure-zsh checkbox picker (no fzf/gum needed).
# Takes the label list as args, draws the UI to stderr, prints the 1-based INDEX of each selected item to stdout.
# First arg is a comma-separated list of pre-ticked indexes ("" = nothing ticked).
# Arg 2: number of option rows at the end of the list (drawn separately, not counted in a/n/selected).
# Returns 1 if the user cancels (q / ESC).
# ponytail: hand-drawn because this machine has no fzf; with fzf, `fzf -m` is enough.
_clearjs_pick() {
  local preset="$1" n_opts="$2"; shift 2
  local -a items=("$@")
  local n=${#items[@]}
  local n_groups=$(( n - n_opts ))
  local -a checked
  local i cur=1 key k2 k3 drawn=0 cnt mark ptr rc=0

  for (( i = 1; i <= n; i++ )); do checked[i]=0; done
  for i in ${(s:,:)preset}; do checked[$i]=1; done

  # terminal defaults to canonical mode -> read -k waits for Enter. Enable raw mode to catch each key.
  # (stdin is still a tty even when the function runs inside $(...); only stdout is captured)
  local saved_stty=""
  if [[ -t 0 ]]; then
    saved_stty=$(stty -g)
    stty -icanon -echo min 1 time 0
  fi

  while true; do
    # redraw from the top of the alternate screen (without alt screen, just print sequentially)
    [[ -n "$saved_stty" ]] && print -nu2 $'\e[H\e[2J'
    print -u2 "clearjs: chọn loại thư mục cần xóa"
    print -u2 "  ↑/↓ di chuyển · Space bật/tắt · a chọn hết · n bỏ hết · Enter xóa · q hủy"
    for (( i = 1; i <= n; i++ )); do
      (( n_opts > 0 && i == n_groups + 1 )) && print -u2 "  ── tùy chọn ──"
      mark="[ ]"; ptr=" "
      (( checked[i] )) && mark="[x]"
      (( i == cur )) && ptr=">"
      print -u2 "$ptr $mark ${items[i]}"
    done
    cnt=0
    for (( i = 1; i <= n_groups; i++ )); do (( checked[i] )) && (( cnt++ )); done
    print -u2 "  đã chọn: $cnt/$n_groups"
    print -u2 "  lần sau chạy nhanh: clearjs -y (xóa hết, không hỏi) · clearjs -h (xem tùy chọn)"
    drawn=1

    if ! read -s -k 1 -u 0 key; then rc=1; break; fi
    case "$key" in
      $'\e')
        if ! read -s -k 1 -u 0 -t 0.05 k2; then rc=1; break; fi
        read -s -k 1 -u 0 -t 0.05 k3
        case "$k3" in
          A) (( cur = cur > 1 ? cur - 1 : n )) ;;
          B) (( cur = cur < n ? cur + 1 : 1 )) ;;
        esac
        ;;
      k) (( cur = cur > 1 ? cur - 1 : n )) ;;
      j) (( cur = cur < n ? cur + 1 : 1 )) ;;
      ' ') (( checked[cur] = ! checked[cur] )) ;;
      a) for (( i = 1; i <= n_groups; i++ )); do checked[i]=1; done ;;
      n) for (( i = 1; i <= n_groups; i++ )); do checked[i]=0; done ;;
      q) rc=1; break ;;
      $'\n'|$'\r') break ;;
    esac
  done

  [[ -n "$saved_stty" ]] && stty "$saved_stty"
  (( rc )) && return 1

  for (( i = 1; i <= n; i++ )); do
    (( checked[i] )) && print -r -- "$i"
  done
  return 0
}

# _clearjs_alt_off: leave the alternate screen (if on it) to print results on the main screen.
_clearjs_alt_off() {
  [[ -n "$alt" ]] && print -n $'\e[?1049l'
  alt=""
  return 0
}

# _clearjs_summary: reprint scan stats on the main screen (alt screen swallows them on exit).
_clearjs_summary() {
  echo "clearjs: quét thấy ${#matches[@]} thư mục."
  (( ${#skipped[@]} > 0 )) && echo "clearjs: bỏ qua ${#skipped[@]} thư mục không nằm trong .gitignore (dùng -a để xóa hết)."
  return 0
}

# _clearjs_progress: draw the in-place delete screen on the alt screen: title, % progress bar, path log below.
# Args: total, log file (one line written per finished delete job), title. Shows only the last log lines that fit.
_clearjs_progress() {
  [[ -n "$alt" ]] || return 0
  local -i total=$1 done_count pct width filled max_log start
  local logf=$2 title=$3
  local -a lines=(${(f)"$(<$logf)"})
  done_count=${#lines}
  pct=$(( total ? done_count * 100 / total : 100 ))
  width=$(( COLUMNS - 20 )); (( width > 50 )) && width=50; (( width < 10 )) && width=10
  filled=$(( total ? width * done_count / total : width ))
  max_log=$(( LINES - 4 )); (( max_log < 1 )) && max_log=1
  # zsh: lines[-n,-1] is empty when n > element count, so compute the start index manually
  start=$(( done_count > max_log ? done_count - max_log + 1 : 1 ))
  # \e[K clears the rest of the line, \e[J clears below: overwrite in place, no flicker like \e[2J
  print -n $'\e[H'
  print -r -- "$title"$'\e[K'
  print -r -- "[${(l:filled::█:)}${(l:width-filled::░:)}] $pct% ($done_count/$total)"$'\e[K'
  print $'\e[K'
  (( done_count > 0 )) && print -rl -- "${(@)^lines[start,-1]}"$'\e[K'
  print -n $'\e[J'
  return 0
}

# clearjs: scan recursively from the current directory and delete JS/TS build/dependency directories
# (node_modules, .next, dist, build, ...). Uses -prune to avoid descending into
# already-matched directories (avoids scanning nested node_modules, slow and redundant).
# Inside a git repo: only delete directories listed in .gitignore (uses "git check-ignore",
# which reads the root .gitignore and nested ones itself, so we don't re-parse them).
clearjs() {
  local auto_yes=0 all=0
  for arg in "$@"; do
    case "$arg" in
      -y) auto_yes=1 ;;
      -a) all=1 ;;
      -h|--help)
        print -r -- "clearjs: xóa thư mục build/dependency JS/TS (node_modules, .next, dist, ...) từ thư mục hiện tại."
        print -r -- "  clearjs       mở màn hình chọn (checkbox), có dòng tùy chọn ở cuối"
        print -r -- "  clearjs -y    xóa hết không hỏi"
        print -r -- "  clearjs -a    xóa cả thư mục không nằm trong .gitignore"
        print -r -- "  clearjs -h    xem hướng dẫn này"
        return 0 ;;
    esac
  done

  # the whole scan + select flow runs on the alternate screen, leaving the main screen clean afterwards
  local alt=""
  if [[ -t 1 ]]; then
    alt=1
    print -n $'\e[?1049h\e[H\e[2J'
  fi

  local targets=(node_modules .next dist build out .turbo .nuxt .svelte-kit .vercel .output coverage .parcel-cache)
  local prune_expr=()
  for d in "${targets[@]}"; do
    prune_expr+=(-o -name "$d")
  done
  prune_expr=("${prune_expr[@]:1}")

  echo "clearjs: đang quét..."
  local matches=()
  while IFS= read -r -d $'\0' f; do
    matches+=("$f")
  done < <(find . -type d \( "${prune_expr[@]}" \) -prune -print0)

  echo "clearjs: tìm thấy ${#matches[@]} thư mục."
  if (( ${#matches[@]} == 0 )); then
    _clearjs_alt_off
    echo "clearjs: không tìm thấy thư mục nào cần xóa."
    return 0
  fi

  local targets_to_delete=() skipped=() title=""
  if (( all )); then
    targets_to_delete=("${matches[@]}")
  elif git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    for f in "${matches[@]}"; do
      if git check-ignore -q -- "$f"; then
        targets_to_delete+=("$f")
      else
        skipped+=("$f")
      fi
    done
    if (( ${#skipped[@]} > 0 )); then
      echo "clearjs: bỏ qua ${#skipped[@]} thư mục (không nằm trong .gitignore, dùng -a để xóa hết)."
    fi
  else
    echo "clearjs: không phải git repo, bỏ qua kiểm tra .gitignore."
    targets_to_delete=("${matches[@]}")
  fi

  # directories outside .gitignore still open the picker: the user ticks the option row to delete them
  if (( ${#targets_to_delete[@]} == 0 && ( auto_yes || ${#skipped[@]} == 0 ) )); then
    _clearjs_alt_off
    _clearjs_summary
    echo "clearjs: không có thư mục nào đủ điều kiện xóa."
    return 0
  fi

  # group by directory name (node_modules, .next, ...) then pick via checkbox (-y skips it, deletes all).
  # directories outside .gitignore are grouped separately (group_extra),
  # deleted only if the last option row is ticked (= -a).
  if (( ! auto_yes )); then
    local -A group_paths group_extra
    local -a group_names=() labels=() preset=()
    local t f2 label
    for f2 in "${targets_to_delete[@]}"; do
      t="${f2:t}"
      [[ -n "${group_paths[$t]}" ]] && group_paths[$t]+=$'\n'
      group_paths[$t]+="$f2"
    done
    for f2 in "${skipped[@]}"; do
      t="${f2:t}"
      [[ -n "${group_extra[$t]}" ]] && group_extra[$t]+=$'\n'
      group_extra[$t]+="$f2"
    done
    group_names=(${(k)group_paths} ${(k)group_extra})
    group_names=(${(ou)group_names})
    local -a on_by_default=(.next dist)
    local -i gi=0 n_opts=0 n_groups=${#group_names[@]} include_extra=0
    for t in "${group_names[@]}"; do
      (( gi++ ))
      local -a gp=(${(f)group_paths[$t]}) ge=(${(f)group_extra[$t]})
      label="$(printf '%-18s %d thư mục' "$t" ${#gp})"
      (( ${#ge} )) && label+=" (+${#ge} ngoài .gitignore)"
      labels+=("$label")
      (( ${on_by_default[(Ie)$t]} )) && preset+=($gi)
    done
    if (( ${#skipped[@]} > 0 )); then
      labels+=("Xóa cả thư mục KHÔNG nằm trong .gitignore (${#skipped[@]} thư mục, = clearjs -a)")
      n_opts=1
    fi

    local picked
    picked=$(_clearjs_pick "${(j:,:)preset}" $n_opts "${labels[@]}") || { _clearjs_alt_off; echo "clearjs: đã hủy."; return 0; }
    local -a picked_idx=(${(f)picked})
    local opt_idx=$(( n_groups + 1 ))
    (( n_opts && ${picked_idx[(Ie)$opt_idx]} )) && include_extra=1
    targets_to_delete=()
    local idx
    local -a picked_names=()
    for idx in "${picked_idx[@]}"; do
      (( idx > n_groups )) && continue
      picked_names+=("${group_names[$idx]}")
      targets_to_delete+=(${(f)group_paths[${group_names[$idx]}]})
      (( include_extra )) && targets_to_delete+=(${(f)group_extra[${group_names[$idx]}]})
    done
    (( include_extra )) && skipped=()
    if (( ${#targets_to_delete[@]} == 0 )); then
      _clearjs_alt_off
      # ticked groups only have directories outside .gitignore -> state the reason, no generic message
      if (( ${#picked_names[@]} > 0 )); then
        echo "clearjs: nhóm đã chọn (${(j:, :)picked_names}) chỉ có thư mục ngoài .gitignore, tick dòng tùy chọn cuối để xóa. Đã hủy."
      else
        echo "clearjs: không chọn thư mục nào, đã hủy."
      fi
      return 0
    fi
    title="clearjs: đang xóa ${#targets_to_delete[@]} thư mục (${(j:, :)picked_names})..."
  else
    title="clearjs: đang xóa ${#targets_to_delete[@]} thư mục..."
  fi

  # fix "Directory not empty": another process (dev server, watcher, Finder creating .DS_Store)
  # writes a new file into the directory while rm is deleting it -> rmdir fails. Retry a few times, report leftovers.
  # parallel delete: rm -rf still has to unlink every inode, so many node_modules = IO-bound,
  # running in parallel is several times faster than sequential. maxjobs=4 (more jobs don't help on APFS).
  # disable job control in the function: avoids printing "[5] - done ( local attempt; ...)" per finished job.
  # count jobs via $jobstates because $(jobs -rp) runs in a subshell and always yields 0
  # -> maxjobs would have no effect.
  # keep the alt screen while deleting: jobs write results to a log file, the wait loop draws progress bar + path log;
  # only after deletion return to the main screen and print the summary.
  setopt local_options no_monitor no_notify local_traps
  zmodload zsh/parameter
  local -a failed=()
  local f logf
  logf=$(mktemp -t clearjs) || { _clearjs_alt_off; echo "clearjs: không tạo được file log tạm."; return 1; }
  local -i maxjobs=4 total=${#targets_to_delete[@]}
  # Ctrl-C: show the cursor again, return to the main screen, clean up the log file
  trap "print -n '\e[?25h'; _clearjs_alt_off; rm -f -- ${(q)logf}; return 130" INT
  if [[ -n "$alt" ]]; then
    print -n $'\e[?25l\e[H\e[2J'
  else
    echo "$title"
  fi
  for f in "${targets_to_delete[@]}"; do
    while (( ${#${(@M)jobstates:#running*}} >= maxjobs )); do
      _clearjs_progress $total "$logf" "$title"
      sleep 0.1
    done
    (
      local attempt
      for attempt in 1 2 3; do
        rm -rf -- "$f" 2>/dev/null
        [[ -e "$f" ]] || break
        sleep 0.3
      done
      if [[ -e "$f" ]]; then
        print -r -- "✗ ${f#./}" >> "$logf"
      else
        print -r -- "✓ ${f#./}" >> "$logf"
      fi
    ) &
  done
  while (( ${#${(@M)jobstates:#running*}} > 0 )); do
    _clearjs_progress $total "$logf" "$title"
    sleep 0.1
  done
  wait
  _clearjs_progress $total "$logf" "$title"
  if [[ -n "$alt" ]]; then
    sleep 0.5
    print -n $'\e[?25h'
  else
    sed 's/^/  /' "$logf"
  fi
  rm -f -- "$logf"
  trap - INT
  _clearjs_alt_off
  _clearjs_summary

  for f in "${targets_to_delete[@]}"; do
    [[ -e "$f" ]] && failed+=("$f")
  done
  echo "clearjs: đã xóa $(( total - ${#failed[@]} ))/$total thư mục."

  if (( ${#failed[@]} > 0 )); then
    echo "clearjs: xóa KHÔNG xong ${#failed[@]} thư mục (có tiến trình đang ghi vào):"
    printf '  %s\n' "${failed[@]}"
    echo "clearjs: tắt dev server / watcher (next dev, vite, tsc --watch, jest --watch), đóng Finder ở thư mục đó, rồi chạy lại."
    return 1
  fi
  echo "clearjs: hoàn tất."
}
