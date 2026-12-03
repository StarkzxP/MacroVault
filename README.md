<img src="art/MacroVaultIcon-400.png" width="128" align="right" alt="MacroVault icon">

# MacroVault

A readable macro window for **WoW Forever**. Every macro is listed by name, and you can drag macros between your account and your characters.

## Why

The game's macro window is a grid of icons, and a macro's name only shows when you hover over it. With many macros it is hard to tell them apart, and moving a macro to another character means copying it by hand.

## What it does

- **Replaces the macro window.** `/macro`, the game menu and the key binding open MacroVault instead. A button in the footer opens the game's window, and a button on the game's window comes back.
- **Every macro by name**, with the first line of its text, and a search box that looks through names and text.
- **Drag and drop between sources.** Drag a macro onto the account or a character to move it. Hold Shift to copy instead (this can be swapped in the options).
- **Logged-out characters too.** Each character's macros are saved when you play it, so you can browse them from any character. A macro sent to a logged-out character is created when that character logs in. A move deletes the original only after the copy exists, and it can be cancelled until then.
- **Action bars kept.** A moved macro goes back on the same action bar buttons.
- **Editor** with the name, icon and text side by side, a character counter, an icon search for spells and items, and Shift-click links from bags and the spellbook.
- **Unsaved changes are never lost by accident.** They are marked in the list and in the editor, and closing the window asks first.
- **Combat aware.** Macros can't be changed in combat, so the window closes when combat starts and comes back when it ends (optional).
- **Blizzard look**, and the EllesmereUI skin when EllesmereUI is installed.

## Options

The gear button next to the close button:

- What Shift does when dropping a macro (copy or move).
- Open MacroVault instead of the game's macro window.
- Put moved macros back on the action bars.
- Close in combat and reopen when it ends.
- Use the EllesmereUI skin (when EllesmereUI is installed).

## Commands

- `/macrovault` or `/mvault` opens and closes the window.

## Installation

Download the latest release and extract the `MacroVault` folder into `World of Warcraft\_forever_\Interface\AddOns`.

## License

MIT. See [LICENSE](LICENSE).
