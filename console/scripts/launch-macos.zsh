#!/bin/zsh -f
export PATH="/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
unsetopt BG_NICE
umask 077

console_dir=${0:A:h:h}
url="http://127.0.0.1:5173"
chrome="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
browser_profile="$HOME/Library/Application Support/Amicus Console/Browser"
log_dir="$HOME/Library/Logs/Amicus Console"
log_file="$log_dir/console.log"
launch_lock="$log_dir/launch.lock"

show_error() {
  /usr/bin/osascript - "$1" <<'APPLESCRIPT'
on run argv
    display alert "Amicus Console" message (item 1 of argv) as critical
end run
APPLESCRIPT
  exit 1
}

console_ready() {
  local probe
  probe=$(/usr/bin/curl --silent --fail --noproxy '*' --max-time 2 "$url/api/__launcher_ready") || return 1
  [[ "$probe" == '{"ready":true}' ]] || return 1
  /usr/bin/curl --silent --fail --noproxy '*' --max-time 2 "$url/" >/dev/null
}

if [[ "$1" == --window ]]; then
  for attempt in {1..60}; do
    if console_ready; then
      exec "$chrome" --user-data-dir="$browser_profile" \
        --no-first-run --no-default-browser-check --app="$url"
    fi
    /bin/sleep 0.5
  done
  exit 1
fi

[[ -x "$chrome" ]] || show_error "Для окна консоли нужен Google Chrome в папке Applications."
/bin/mkdir -p "$log_dir" || show_error "Не удалось создать папку журналов."
: >> "$launch_lock" || show_error "Не удалось создать файл блокировки запуска."
zmodload zsh/system || show_error "Не удалось подготовить запуск консоли."
zsystem flock -t 35 -f lock_fd "$launch_lock" || show_error "Консоль всё ещё запускается. Попробуй открыть ярлык ещё раз."

if console_ready; then
  # Chrome forwards the window request to the instance using this profile.
  /usr/bin/nohup /bin/zsh "${0:A}" --window >> "$log_file" 2>&1 < /dev/null &!
  exit 0
fi

if /usr/bin/curl --silent --noproxy '*' --max-time 2 "$url/" >/dev/null; then
  show_error "Порт 5173 уже занят. Если консоль запущена из терминала, сначала останови её там."
fi

cd "$console_dir" || show_error "Папка консоли не найдена — $console_dir."
[[ -r .env ]] || show_error "Файл настроек не найден — $console_dir/.env."
command -v npm >/dev/null || show_error "Не найден npm."
[[ -x node_modules/.bin/concurrently && -x node_modules/.bin/vite && -x node_modules/.bin/tsx ]] ||
  show_error "Установи зависимости консоли командой npm ci в папке $console_dir."

export VITE_AMICUS_CONSOLE_LAUNCHER=1
/usr/bin/nohup npm run start:launcher > "$log_file" 2>&1 < /dev/null &!
server_pid=$!
for attempt in {1..60}; do
  console_ready && exit 0
  kill -0 "$server_pid" 2>/dev/null || break
  /bin/sleep 0.5
done

show_error "Консоль не запустилась. Подробности в журнале — $log_file."
