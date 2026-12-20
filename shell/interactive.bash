# Portable Arch shell preferences, without overwriting Ubuntu .bashrc.
case "$-" in *i*) ;; *) return ;; esac
export EDITOR=hx VISUAL=hx SUDO_EDITOR=hx PATH="$HOME/.cargo/bin:$HOME/.local/bin:$PATH"
HISTSIZE=10000 HISTFILESIZE=20000 HISTCONTROL=erasedups:ignorespace
HISTTIMEFORMAT='%F %T '
shopt -s histappend cmdhist
alias grep='grep --color=auto'
if ! type diskler >/dev/null 2>&1; then
  alias diskler='python3 "$HOME/.config/kubuntu-config/diskler.py"'
fi
if command -v eza >/dev/null; then
  alias ls='eza --icons=auto --group-directories-first'
  alias ll='eza -lah --icons=auto --group-directories-first --git'
  alias la='eza -a --icons=auto --group-directories-first'
  alias lt='eza --tree --level=2 --icons=auto --group-directories-first'
  alias tree='eza --tree --icons=auto --group-directories-first'
fi
export FZF_DEFAULT_OPTS="\
--height=40% \
--layout=reverse \
--border=rounded \
--info=inline \
--prompt='  ' \
--pointer='❯' \
--marker='✓' \
--color=bg:#20242c,bg+:#434c5e,fg:#d8dee9,fg+:#eceff4 \
--color=hl:#88c0d0,hl+:#8fbcbb \
--color=info:#81a1c1,prompt:#88c0d0,pointer:#a3be8c \
--color=marker:#b48ead,spinner:#81a1c1,header:#5e81ac \
--color=border:#4c566a,gutter:#20242c"
command -v fzf >/dev/null && eval "$(fzf --bash 2>/dev/null)" || true
command -v starship >/dev/null && eval "$(starship init bash)"
command -v hx >/dev/null || alias hx='helix'
y() {
  local tmp cwd
  tmp="$(mktemp -t yazi-cwd.XXXXXX)" || return
  yazi "$@" --cwd-file="$tmp"
  cwd="$(cat "$tmp")"; rm -f -- "$tmp"
  [[ -d "$cwd" && "$cwd" != "$PWD" ]] && builtin cd -- "$cwd" || true
}
yc() { y "$@"; }
# Initialize last: Starship and other prompt handlers may overwrite PROMPT_COMMAND.
command -v zoxide >/dev/null && eval "$(zoxide init bash)"

# ble.sh provides Fish-style autosuggestions in interactive Bash (Alacritty).
# Keep the existing user-local installation when present; otherwise use APT.
# Skip detached/redirected interactive Bash subprocesses (no controlling TTY).
if [[ -t 0 && -t 1 && -t 2 ]]; then
  if [[ -z ${BLE_VERSION-} ]]; then
    if [[ -r "$HOME/.local/share/blesh/ble.sh" ]]; then
      source -- "$HOME/.local/share/blesh/ble.sh"
    elif [[ -r /usr/share/blesh/ble.sh ]]; then
      source -- /usr/share/blesh/ble.sh
    fi
  fi
  if [[ -n ${BLE_VERSION-} ]]; then
    bleopt complete_auto_complete=1 complete_auto_delay=100
    ble-face auto_complete='fg=242'
  fi
fi
