# ON NEW INSTALLATIONS, MAKE SURE THE FOLLOWING PACKAGES ARE INSTALLED (example is CachyOS):
# zsh oh-my-zsh-git zsh-autosuggestions zsh-theme-powerlevel10k powerline

# ==============================================================================
# Oh-My-ZSH
# ==============================================================================
# If you come from bash you might have to change your $PATH.
export PATH=$HOME/.bin:$HOME/.local/bin:$PATH

# Path to your Oh My Zsh installation.
ZSH=/usr/share/oh-my-zsh/

# Set name of the theme to load --- if set to "random", it will
# load a random theme each time Oh My Zsh is loaded, in which case,
# to know which specific one was loaded, run: echo $RANDOM_THEME
# See https://github.com/ohmyzsh/ohmyzsh/wiki/Themes
ZSH_THEME="robbyrussell"
# ! Doesn't matter. Random spams the console though. P10K is defined below !

# Set list of themes to pick from when loading at random
# Setting this variable when ZSH_THEME=random will cause zsh to load
# a theme from this variable instead of looking in $ZSH/themes/
# If set to an empty array, this variable will have no effect.
# ZSH_THEME_RANDOM_CANDIDATES=( "robbyrussell" "agnoster" )

# Uncomment the following line to use case-sensitive completion.
# CASE_SENSITIVE="true"

# Uncomment the following line to use hyphen-insensitive completion.
# Case-sensitive completion must be off. _ and - will be interchangeable.
# HYPHEN_INSENSITIVE="true"

# Uncomment one of the following lines to change the auto-update behavior
# zstyle ':omz:update' mode disabled  # disable automatic updates
# zstyle ':omz:update' mode auto      # update automatically without asking
# zstyle ':omz:update' mode reminder  # just remind me to update when it's time

# Uncomment the following line to change how often to auto-update (in days).
# zstyle ':omz:update' frequency 13

# Uncomment the following line if pasting URLs and other text is messed up.
# DISABLE_MAGIC_FUNCTIONS="true"

# Uncomment the following line to disable colors in ls.
# DISABLE_LS_COLORS="true"

# Uncomment the following line to disable auto-setting terminal title.
# DISABLE_AUTO_TITLE="true"

# Uncomment the following line to enable command auto-correction.
# ENABLE_CORRECTION="true"

# Uncomment the following line to display red dots whilst waiting for completion.
# You can also set it to another string to have that shown instead of the default red dots.
# e.g. COMPLETION_WAITING_DOTS="%F{yellow}waiting...%f"
# Caution: this setting can cause issues with multiline prompts in zsh < 5.7.1 (see #5765)
# COMPLETION_WAITING_DOTS="true"

# Uncomment the following line if you want to disable marking untracked files
# under VCS as dirty. This makes repository status check for large repositories
# much, much faster.
# DISABLE_UNTRACKED_FILES_DIRTY="true"

# Uncomment the following line if you want to change the command execution time
# stamp shown in the history command output.
# You can set one of the optional three formats:
# "mm/dd/yyyy"|"dd.mm.yyyy"|"yyyy-mm-dd"
# or set a custom format using the strftime function format specifications,
# see 'man strftime' for details.
# HIST_STAMPS="mm/dd/yyyy"

# Would you like to use another custom folder than $ZSH/custom?
# ZSH_CUSTOM=/path/to/new-custom-folder

# Which plugins would you like to load?
# Standard plugins can be found in $ZSH/plugins/
# Custom plugins may be added to $ZSH_CUSTOM/plugins/
# Example format: plugins=(rails git textmate ruby lighthouse)
# Add wisely, as too many plugins slow down shell startup.
plugins=(git)

# User configuration

# export MANPATH="/usr/local/man:$MANPATH"

# You may need to manually set your language environment
# export LANG=en_US.UTF-8

# Preferred editor for local and remote sessions
# if [[ -n $SSH_CONNECTION ]]; then
#   export EDITOR='vim'
# else
#   export EDITOR='nvim'
# fi

# Compilation flags
# export ARCHFLAGS="-arch $(uname -m)"

# Set personal aliases, overriding those provided by Oh My Zsh libs,
# plugins, and themes. Aliases can be placed here, though Oh My Zsh
# users are encouraged to define aliases within a top-level file in
# the $ZSH_CUSTOM folder, with .zsh extension. Examples:
# - $ZSH_CUSTOM/aliases.zsh
# - $ZSH_CUSTOM/macos.zsh
# For a full list of active aliases, run `alias`.
#
# Example aliases
# alias zshconfig="mate ~/.zshrc"
# alias ohmyzsh="mate ~/.oh-my-zsh"

ZSH_CACHE_DIR=$HOME/.cache/oh-my-zsh
if [[ ! -d $ZSH_CACHE_DIR ]]; then
  mkdir $ZSH_CACHE_DIR
fi

source $ZSH/oh-my-zsh.sh

# AUR plugins
source /usr/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh

# GPG
export GPG_TTY=$(tty)
gpg-connect-agent updatestartuptty /bye >/dev/null 2>&1

# ==============================================================================
# Powerlevel10k config
# ==============================================================================
# To customize run `p10k configure`
source /usr/share/zsh-theme-powerlevel10k/powerlevel10k.zsh-theme
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi
[[ ! -f ~/.p10k.zsh ]] || source ~/.p10k.zsh

# ==============================================================================
# Environment & PATH Configuration
# ==============================================================================

# Start SSH Agent if not already running
if [ -n "$SSH_AUTH_SOCK" ]; then
    :
else
    eval "$(ssh-agent >/dev/null 2>&1)"
fi

# Path expansions
export PATH="$PATH:$HOME/.local/bin:/opt/miniconda3/bin:$HOME/.cargo/bin:$HOME/.lmstudio/bin"

export EDITOR="nvim"

# ==============================================================================
# Shell Aliases
# ==============================================================================

alias s="stream"
alias v="video"
alias ve="video_exit"
alias m="music"
alias lg="lazygit"
alias q="qwen"
alias n="nvim"
alias w="workspace"
alias clms="claude_lmstudio"

# ==============================================================================
# Functions
# ==============================================================================

stream() {
    local url="$1"
    local output_template="%(title)s.%(ext)s"
    local max_retries=10
    local retry_delay=5
    local retry_count=0

    while [[ $retry_count -lt $max_retries ]]; do
        echo "Starting download attempt $((retry_count + 1)) of $max_retries..."
        local start_time=$(date +%s)
        yt-dlp --cookies-from-browser "firefox:/home/saku/.waterfox/2stt350e.default-release" -o "$HOME/Videos/NSFW/Streams/$output_template" --merge-output-format mkv "$url"
        local end_time=$(date +%s)
        local execution_time=$((end_time - start_time))

        if [[ $execution_time -gt 30 ]]; then
            echo "Last execution took longer than 30s, resetting retry count."
            retry_count=0
        else
            retry_count=$((retry_count + 1))
        fi

        if [[ $retry_count -lt $max_retries ]]; then
            echo "Waiting $retry_delay seconds before retrying..."
            sleep $retry_delay
            retry_delay=$((retry_delay + 5))
        fi
    done

    if [[ $retry_count -eq $max_retries ]]; then
        echo "Max retries ($max_retries) reached. Exiting."
    else
        echo "Download completed successfully."
    fi
}

video() {
    local url="$1"
    local output_template="%(title)s.%(ext)s"
    echo "Starting video download..."
    yt-dlp --cookies-from-browser "firefox:/home/saku/.waterfox/2stt350e.default-release" -o "$HOME/Videos/$output_template" --merge-output-format mkv "$url"
    echo "Video download completed."
}

video_exit() {
    video "$1"
    exit $?
}

music() {
    local url="$1"
    local output_template="%(title)s.%(ext)s"
    echo "Starting audio extraction..."
    yt-dlp --cookies-from-browser "firefox:/home/saku/.waterfox/2stt350e.default-release" -o "$HOME/Music/$output_template" -x --audio-format flac --embed-metadata --embed-thumbnail "$url"
    echo "Audio extraction completed."
}

workspace() {
    local name="$1"
    cd "$HOME/Workspace/$name" || {
        echo "ERROR: Project '$name' not found in workspace folder!"
        return 1
    }
    nvim .
}

claude_lmstudio() {
    export ANTHROPIC_BASE_URL=http://localhost:1234
    export ANTHROPIC_AUTH_TOKEN=lmstudio
    claude --model "$1"
}

reencode_videos_range() {
    local range_start=$1
    local range_end=$2
    for i in $(seq "$range_start" "$range_end"); do
        echo "> $i"
        ffmpeg -i "${i}_1.mp4" -i "${i}_2.mp4" -vcodec copy "out_${i}.mp4"
    done
}

encode_av1() {
    if [ -z "$1" ]; then
        echo "Usage: encode_av1 <filename>"
        return 1
    fi

    local input="$1"

    if [ ! -f "$input" ]; then
        echo "Error: File '$input' not found."
        return 1
    fi

    local filename="${input%.*}"
    local output="${filename}.av1.mkv"

    ffmpeg -i "$input" -c:v libsvtav1 -preset 6 -crf 30 -c:a copy "$output"
}

encode_av1_dir() {
    if [ -z "$1" ]; then
        echo "Usage: encode_av1_dir <filename>"
        return 1
    fi

    local input="$1"

    if [ ! -f "$input" ]; then
        echo "Error: File '$input' not found."
        return 1
    fi

    mkdir -p enc || true

    local filename="${input%.*}"
    local output="enc/${filename}.mkv"

    ffmpeg -i "$input" -c:v libsvtav1 -preset 6 -crf 30 -c:a copy "$output"
}

encode_av1_dir_lower_priority() {
    (
        renice -n 15 $$ > /dev/null 2>&1
        encode_av1_dir "$@"
    )
}

homelab() {
  ssh -p 2222 saku@192.168.178.200
}

homelab_unlock() {
  ssh -p 2223 root@192.168.178.200
}

# Git functions

# Print the path of the worktree that has the given local branch checked out.
_worktree_for_branch() {
  git worktree list --porcelain | awk -v ref="refs/heads/$1" '
    /^worktree / { wt = substr($0, 10) }
    /^branch / && $2 == ref { print wt; exit }
  '
}

# Switch to origin/<branch>, unless a worktree already has <branch> checked
# out, in which case just cd into that worktree (git would refuse to switch).
_switch_or_enter_worktree() {
  local branch="$1" wt target prefix
  wt="$(_worktree_for_branch "$branch")"

  if [[ -n "$wt" && -d "$wt" ]]; then
    if [[ "${PWD:A}" != "${wt:A}" && "${PWD:A}" != "${wt:A}"/* ]]; then
      # Keep the current subdirectory (e.g. Examples/) if the worktree has it.
      prefix="$(git rev-parse --show-prefix 2>/dev/null)"
      prefix="${prefix%/}"
      if [[ -n "$prefix" && -d "${wt:A}/${prefix}" ]]; then
        target="${wt:A}/${prefix}"
      else
        target="${wt:A}"
      fi

      cd "$target" || return
      echo "→ switched to worktree: $target"
      return 0
    fi
  fi

  git switch -C "$branch" "origin/${branch}"
}

pr() {
  local n="$1"

  # OLD for Forgejo:
  # git fetch origin "+refs/pull/${n}/head:refs/remotes/origin/pr-${n}"
  # git switch -C "pr-${n}" "refs/remotes/origin/pr-${n}"

  # NEW for GitLab:
  git fetch
  _switch_or_enter_worktree "pr-${n}"
}

main() {
  git fetch
  _switch_or_enter_worktree main
}

alias g='git'
alias c='cargo'
alias cr='cargo run'

prcr() {
  local n="$1"
  (( $# > 0 )) && shift
  
  pr "$n"
  cr "$@"
}
alias prr='prcr'

branch() {
  local n="$1"
  git fetch origin "$n"
  git switch "$n"
}
alias b='branch'

