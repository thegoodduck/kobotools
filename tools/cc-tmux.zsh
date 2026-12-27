# Source from ~/.zshrc: `claude` typed in a normal terminal tab runs inside tmux (socket "cc"),
# so the Kobo app "Claude Code" can see and drive it. The tab still shows it like before.
# Opt out once with `command claude`, or for good with KT_NO_CC_TMUX=1.
_kt_cc_conf="${0:A:h}/cc-tmux.conf"
claude() {
  if [[ -n $TMUX || -n $KT_NO_CC_TMUX || ! -t 0 || ! -t 1 ]] || ! (( $+commands[tmux] )); then
    command claude "$@"; return
  fi
  local name="cc-${${PWD:t}//[^A-Za-z0-9_-]/}-$$"
  tmux -L cc -f "$_kt_cc_conf" start-server \; source-file "$_kt_cc_conf" 2>/dev/null
  tmux -L cc -f "$_kt_cc_conf" new-session -s "${name:0:40}" -c "$PWD" \
    -e COLORTERM=truecolor -- "${commands[claude]}" "$@"
}
