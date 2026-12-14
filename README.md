# PSStonks

Stock price charts in the terminal, written in PowerShell 7. A port of [stonks](https://github.com/ericm/stonks) by ericm.

Quotes come from the Yahoo Finance chart API. Works on pwsh 7 for macOS, Linux, and Windows. No extra modules.

## Install

Clone this repository and import the module:

```powershell
git clone https://github.com/jorgeasaurus/PSStonks.git
Import-Module ./PSStonks/PSStonks.psd1
```

To load it by name, copy the repository folder to a `PSStonks` directory on `$env:PSModulePath` (the folder must contain `PSStonks.psd1`), then:

```powershell
Import-Module PSStonks
```

`Get-Stonk` is also available as `stonks` and `Show-StonkChart`.

## Usage

```powershell
stonks AMD
stonks AMD MSFT
stonks -i 5m -e AMD
stonks -w AMD
stonks -y AMD
stonks -ytd AMD
stonks -d 4 AMD
stonks -t ascii AMD
stonks -t braille AMD
stonks -s AMD -n "Advanced Micro Devices"
stonks
stonks -r AMD
stonks -v
```

| Flag | Meaning |
| --- | --- |
| `-i` / `-Interval` | Bar size: `1m`, `2m`, `5m`, `15m`, `30m`, `60m`, `90m`, `1h`, `1d`, `5d`, `1wk`, `1mo`, `3mo`. Default `15m`. |
| `-w` / `-Week` | Last 7 days at `1h`. |
| `-y` / `-Year` | Last year at `5d`. |
| `-ytd` / `-YearToDate` | From 1 January at `5d`. |
| `-d` / `-Days` | The local calendar day N days ago, 00:00 through 23:00. |
| `-e` / `-Extra` | Pre-market and post-market bars. Intraday queries only. |
| `-t` / `-Theme` | `line` (default), `ascii`, or `braille`. |
| `-Width` | Plot width in columns. Default 80. |
| `-C` / `-Columns` | Charts side by side. Default 1. |
| `-s` / `-Save`, `-n` / `-Name` | Add a favourite. |
| `-r` / `-Remove` | Remove a favourite. |

With no ticker, `stonks` charts the saved favourites. The line stroke is green when the close is up and red when it is down. The shaded area, dotted grid, and last-close marker are bright black. `ascii` is selected when `TERM` is `dumb` or the output encoding is ASCII, unless `-Theme` is set. `braille` is opt-in. On a limited host the line theme uses `.` and `*` in place of the dotted grid and round marker.

Favourites and theme live in a JSON file:

- Windows: `%APPDATA%\psstonks\config.json`
- macOS and Linux: `$XDG_CONFIG_HOME/psstonks/config.json`, or `~/.config/psstonks/config.json`
- Override with `$env:PSSTONKS_CONFIG`

```json
{
  "defaultTheme": "line",
  "favouritesHeight": 12,
  "standaloneHeight": 12,
  "favourites": {
    "AMD": "Advanced Micro Devices"
  }
}
```

`defaultTheme` is `line`, `ascii`, or `braille`.

## License

PSStonks is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, version 3. See `LICENSE`.

PSStonks is a port of [ericm/stonks](https://github.com/ericm/stonks) by ericm, also licensed under the GNU General Public License version 3. Yahoo Finance chart data, the terminal chart themes, and the saved favourites list follow that program.
