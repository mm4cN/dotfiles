{ config, pkgs, lib, ... }:

let
  zsh-ssh = pkgs.fetchFromGitHub {
    owner = "sunlei";
    repo = "zsh-ssh";
    rev = "master";
    hash = "sha256-1yJasYai4+T8j76lCvIhSFh4fm7VUoF4F4E+v8WSr2I=";
  };

  ohMyZshCustom = pkgs.runCommand "oh-my-zsh-custom" { } ''
    mkdir -p $out/plugins
    ln -s ${zsh-ssh} $out/plugins/zsh-ssh
  '';

  conanNoTests = pkgs.conan.overrideAttrs (_: {
    doCheck = false;
    doInstallCheck = false;
  });

  platformioNoTests = pkgs.platformio.overrideAttrs (_: {
    doCheck = false;
    doInstallCheck = false;
  });

  mcpServerGit = pkgs.writeShellApplication {
    name = "mcp-server-git";
    runtimeInputs = [
      pkgs.uv
      pkgs.git
    ];
    text = ''
      exec uvx mcp-server-git "$@"
    '';
  };
in
{
  home.stateVersion = "25.05";
  home.enableNixpkgsReleaseCheck = false;

    home.file.".npmrc".text = ''
    prefix=${config.home.homeDirectory}/.local/npm
  '';
  home.sessionPath = [
    "${config.home.homeDirectory}/.local/npm/bin"
    "${config.home.homeDirectory}/.local/bin"
  ];

  programs.home-manager.enable = true;

  programs.fzf = {
    enable = true;
    enableZshIntegration = true;
  };

  programs.zoxide = {
    enable = true;
    enableZshIntegration = true;
  };

  
  programs.bash = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    enable = true;
    initExtra = ''
      case $- in
        *i*)
          if command -v zsh >/dev/null 2>&1 && [[ -z "$ZSH_VERSION" ]]; then
            exec zsh
          fi
          ;;
      esac
    '';
  };

  programs.zsh = {
    enable = true;
    enableCompletion = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;

    oh-my-zsh = {
      enable = true;
      theme = "robbyrussell";
      custom = "${ohMyZshCustom}";

      plugins = [
        "git"
        "sudo"
        "docker"
        "zsh-ssh"
      ];
    };

    history = {
      path = "$HOME/.zhistory";
      size = 999;
      save = 1000;
      share = true;
      ignoreDups = true;
      expireDuplicatesFirst = true;
    };

    shellAliases = {
      sl = "ls";
      cd = "z";
    };

    initContent = lib.mkMerge [
      (lib.mkOrder 550 ''
        CASE_SENSITIVE="true"
        fpath+=("${pkgs.zsh-completions}/share/zsh/site-functions")
      '')

      ''
        zstyle ':omz:update' mode auto
        zstyle ':completion:*:*:docker:*' option-stacking yes
        zstyle ':completion:*:*:docker-*:*' option-stacking yes

        setopt hist_verify

        bindkey '^[[A' history-search-backward
        bindkey '^[[B' history-search-forward
        bindkey "^[[1;3C" forward-word
        bindkey "^[[1;3D" backward-word

        PROMPT=''${PROMPT/\%c/\%~}

        export FZF_DEFAULT_OPTS=" \
        --color=bg+:#363a4f,bg:#24273a,spinner:#f4dbd6,hl:#ed8796 \
        --color=fg:#cad3f5,header:#ed8796,info:#c6a0f6,pointer:#f4dbd6 \
        --color=marker:#b7bdf8,fg+:#cad3f5,prompt:#c6a0f6,hl+:#ed8796 \
        --color=selected-bg:#494d64 \
        --multi"

        export FZF_CTRL_T_OPTS="
          --walker-skip .git,node_modules,target
          --preview 'bat -n --color=always {}'
          --bind 'ctrl-/:change-preview-window(down|hidden|)'"

        export FZF_ALT_C_OPTS="
          --walker-skip .git,node_modules,target
          --preview 'tree -C {}'"

        [[ -f ~/.auths ]] && source ~/.auths
        [[ -f "$HOME/.cargo/env" ]] && . "$HOME/.cargo/env"
      ''
    ];

  };

  home.packages = with pkgs; [
    # Fonts
    nerd-fonts.meslo-lg

    # Shell & Terminal
    zsh-completions
    tmux
    wezterm

    # Editor
    neovim
    tree-sitter
    stylua

    # Git
    git
    git-lfs
    delta
    lazygit

    # MCP
    mcpServerGit

    # Containers
    lazydocker

    # Search & CLI utilities
    fd
    ripgrep
    fzf
    bat
    tree
    htop

    # Python
    uv

    # Node.js
    nodejs

    # C/C++
    llvmPackages.clang-tools
    ninja
    conanNoTests
    lldb

    # Embedded
    platformioNoTests

    # Go
    go
    gopls
    golangci-lint
    delve
    gofumpt

    # Rust
    rustup

    # Multimedia
    ffmpeg
    mediainfo
    sox

    # AI / LLM
    ollama

    # Networking
    curl
    wget

    # Archives
    unzip
    zip

    # JSON/YAML
    yq
    jq

    # Navigation
    zoxide

    # Measurements
    hyperfine

    # Utilities
    nixd
    nixfmt
    glab
  ];

  home.file.".config/nvim".source = ./nvim/.config/nvim;
  home.file.".config/wezterm".source = ./wezterm/.config/wezterm;
  home.file.".config/herdr/config.toml".source = ./herdr/.config/herdr/config.toml;
  home.file.".tmux.conf".source = ./tmux/.tmux.conf;
  home.file.".local/share/nvim/agent-skills".source = ./agent-skills;
  home.sessionVariables.CLAUDE_CODE_CERT_STORE = "bundled,system";
}
