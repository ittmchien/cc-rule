# clearjs + helper: được source từ ~/.zshrc (lưu trong repo cc-rule)

# _clearjs_pick: checkbox picker thuần zsh (không cần fzf/gum).
# Nhận list nhãn làm arg, vẽ UI ra stderr, in ra stdout INDEX (1-based) của các mục được chọn.
# Arg đầu là chuỗi các index tick sẵn, cách nhau bởi dấu phẩy ("" = không tick gì).
# Arg 2: số dòng tùy chọn ở cuối list (vẽ tách riêng, không tính vào a/n/đã chọn).
# Trả 1 nếu người dùng hủy (q / ESC).
# ponytail: tự vẽ vì máy không có fzf; có fzf thì thay bằng `fzf -m` là đủ.
_clearjs_pick() {
  local preset="$1" n_opts="$2"; shift 2
  local -a items=("$@")
  local n=${#items[@]}
  local n_groups=$(( n - n_opts ))
  local -a checked
  local i cur=1 key k2 k3 drawn=0 cnt mark ptr rc=0

  for (( i = 1; i <= n; i++ )); do checked[i]=0; done
  for i in ${(s:,:)preset}; do checked[$i]=1; done

  # terminal mặc định ở canonical mode -> read -k phải chờ Enter. Bật raw để bắt từng phím.
  # (stdin vẫn là tty kể cả khi hàm chạy trong $(...), chỉ stdout bị bắt)
  local saved_stty=""
  if [[ -t 0 ]]; then
    saved_stty=$(stty -g)
    stty -icanon -echo min 1 time 0
  fi

  while true; do
    # vẽ lại từ đầu màn hình phụ (không dùng alt screen thì cứ in nối tiếp)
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

# _clearjs_alt_off: rời alternate screen (nếu đang ở đó) để in kết quả ra màn hình chính.
_clearjs_alt_off() {
  [[ -n "$alt" ]] && print -n $'\e[?1049l'
  alt=""
  return 0
}

# _clearjs_summary: in lại số liệu quét ra màn hình chính (alt screen nuốt mất khi thoát).
_clearjs_summary() {
  echo "clearjs: quét thấy ${#matches[@]} thư mục."
  (( ${#skipped[@]} > 0 )) && echo "clearjs: bỏ qua ${#skipped[@]} thư mục không nằm trong .gitignore (dùng -a để xóa hết)."
  return 0
}

# _clearjs_progress: vẽ màn hình xóa tại chỗ trên alt screen: tiêu đề, progress bar %, log path bên dưới.
# Arg: total, file log (mỗi job xóa xong ghi 1 dòng), tiêu đề. Chỉ hiện các dòng log cuối vừa màn hình.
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
  # zsh: lines[-n,-1] ra rỗng khi n > số phần tử, nên tính index bắt đầu thủ công
  start=$(( done_count > max_log ? done_count - max_log + 1 : 1 ))
  # \e[K xóa phần thừa cuối dòng, \e[J xóa phần dưới: ghi đè tại chỗ, không nháy như \e[2J
  print -n $'\e[H'
  print -r -- "$title"$'\e[K'
  print -r -- "[${(l:filled::█:)}${(l:width-filled::░:)}] $pct% ($done_count/$total)"$'\e[K'
  print $'\e[K'
  (( done_count > 0 )) && print -rl -- "${(@)^lines[start,-1]}"$'\e[K'
  print -n $'\e[J'
  return 0
}

# clearjs: quét đệ quy từ thư mục hiện tại, xóa các thư mục build/dependency của JS/TS
# (node_modules, .next, dist, build, ...). Dùng -prune để không lặn vào bên trong
# các thư mục đã match (tránh quét node_modules lồng nhau, chậm và thừa).
# Nếu đang trong git repo: chỉ xóa thư mục nằm trong .gitignore (dùng "git check-ignore",
# tool này tự đọc .gitignore gốc lẫn .gitignore ở thư mục con, không tự parse lại).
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

  # cả quá trình quét + chọn chạy trên alternate screen, xong trả màn hình chính về sạch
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

  # còn thư mục ngoài .gitignore thì vẫn mở picker: người dùng tick dòng tùy chọn để xóa chúng
  if (( ${#targets_to_delete[@]} == 0 && ( auto_yes || ${#skipped[@]} == 0 ) )); then
    _clearjs_alt_off
    _clearjs_summary
    echo "clearjs: không có thư mục nào đủ điều kiện xóa."
    return 0
  fi

  # gom theo tên thư mục (node_modules, .next, ...) rồi cho chọn bằng checkbox (-y bỏ qua, xóa hết).
  # thư mục ngoài .gitignore gom riêng (group_extra), chỉ xóa khi tick dòng tùy chọn cuối (= -a).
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
      # nhóm đã tick chỉ còn thư mục ngoài .gitignore -> nói rõ lý do, không báo chung chung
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

  # fix "Directory not empty": tiến trình khác (dev server, watcher, Finder tạo .DS_Store)
  # ghi file mới vào thư mục đúng lúc rm đang xóa -> rmdir fail. Retry vài lần, còn sót thì báo.
  # xóa song song: rm -rf vẫn phải unlink từng inode, nên nhiều node_modules = IO-bound,
  # chạy song song nhanh hơn tuần tự nhiều lần. maxjobs=4 (APFS quá nhiều job không nhanh thêm).
  # tắt job control trong hàm: không in "[5] - done ( local attempt; ...)" mỗi job xong.
  # đếm job qua $jobstates vì $(jobs -rp) chạy trong subshell luôn ra 0 -> maxjobs không có tác dụng.
  # giữ alt screen lúc xóa: job ghi kết quả vào file log, vòng chờ vẽ progress bar + log path;
  # xóa xong mới về màn hình chính in tổng kết.
  setopt local_options no_monitor no_notify local_traps
  zmodload zsh/parameter
  local -a failed=()
  local f logf
  logf=$(mktemp -t clearjs) || { _clearjs_alt_off; echo "clearjs: không tạo được file log tạm."; return 1; }
  local -i maxjobs=4 total=${#targets_to_delete[@]}
  # Ctrl-C: hiện lại con trỏ, về màn hình chính, dọn file log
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
