# dotfiles

This is where i store all of my dot files for development

## setup

You will need stow for this to work, this can be installed using 
`brew install stow` or `sudo dnf install stow`.

Run the following commands to get everything installed.
```bash
git clone git@github.com:Diego-Llanes/dotfiles.git
cd dotfiles
stow -t ~ .
```
This will create symlinks for all of the files that are in this to your home, instantly setting you up.
