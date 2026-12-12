# Hyprland + Quickshell + rofi
This is my minimal Hyprland setup. Uses Mid Ocean by Fredrick Judd Waugh as background and for the colorscheme. A lot of the UI elements have been inspired by Marathon(2025).
![ss1](assets/empty-1.png)
![ss1](assets/drun.png)
![ss1](assets/main.png)
![ss1](assets/nvim.png)
![ss1](assets/lockscreen-1.png)
![ss1](assets/sddm-1.png)
the neovim config is at [maykashyap/nvim](https://github.com/maykashyap/nvim).

## Install
GNU Stow is being used so after cloning this repo,
* Install ``` stow ``` on your machine
* Enter the dotfiles folder (to be placed in ```$HOME```) and run ```stow . --dotfiles```
* Dandy.
_**Packages:**_
```packages.md``` contains a list of all user installed packages from pacman **and yay**, using the command 
```bash
pacman -Qqe > packages.md
``` 

This list can be used to easilty reinstall all dependecies of this config along with many handy destop services like bluetooth, using
```bash
yay -S - < packages.md
```

As you can see having ```yay``` installed is a prerequisite for this.
This used to be a list reserved for only the package that contribute to a functional desktop experience. Now I have added pretty much everything I like to have like ```blender```,```spotify``` and similar stuff. I also added ```nvidia```, maybe it or some other package causes problems so dont take this list as a shortcut still do needed homework.
