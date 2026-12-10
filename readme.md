
```bash
git clone https://github.com/AbertBenjamin/dotfiles ~/dotfiles && cd ~/dotfiles

stow zsh nvim tmux ghostty git yazi ideavim docker direnv   # felles
stow kanata                                          # linux
stow aerospace karabiner                             # macos
```

NixOS (`nixos/`, stowes ikke). Skrivebord (COSMIC, Plasma, niri) ligger i
`nixos/desktops/` og legges ut av Nix, ikke stow:

```bash
sudo nixos-rebuild switch --flake ~/dotfiles/nixos'#nixos'
```
