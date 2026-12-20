# Automatic Sewage and Water Export

[![PDX Mods subscribers](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fapi.paradox-interactive.com%2Fmods%3FmodId%3D173226%26os%3Dwindows&query=%24.modDetail.subscriptions&label=PDX%20Mods&suffix=%20subscribers&color=2d6cdf&cacheSeconds=3600)](https://mods.paradoxplaza.com/mods/173226/Windows)
[![Likes](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fapi.paradox-interactive.com%2Fmods%3FmodId%3D173226%26os%3Dwindows&query=%24.modDetail.ratingsTotal&label=likes&color=e05d6f&cacheSeconds=3600)](https://mods.paradoxplaza.com/mods/173226/Windows)
[![Mod version](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fapi.paradox-interactive.com%2Fmods%3FmodId%3D173226%26os%3Dwindows&query=%24.modDetail.userModVersion&label=version&color=3fb950&cacheSeconds=3600)](https://mods.paradoxplaza.com/mods/173226/Windows)
[![Game version](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fapi.paradox-interactive.com%2Fmods%3FmodId%3D173226%26os%3Dwindows&query=%24.modDetail.requiredVersion&label=Cities%3A%20Skylines%20II&color=8a63d2&cacheSeconds=3600)](https://mods.paradoxplaza.com/mods/173226/Windows)

A Cities: Skylines II mod that trades water and sewage with neighbouring cities as if you had built an outside pipe connection, without building one.

![Automatic Sewage and Water Export](Properties/Screenshots/00-hero.jpg)

## What it does

- **Exports surplus water.** Pumps that make more than the city uses sell the rest to neighbouring cities, and the income shows in the budget under Service Trade.
- **Exports sewage.** Sewage that isn't treated is sent out of the city, at the usual cost, so it never backs up.
- **Imports water for grids without a pump.** A separate pipe grid with no pump of its own buys the water it needs.
- **Keeps separate grids separate.** Each grid gets its own connection. Two grids are never linked to each other through the mod.
- **Finds new grids by itself.** The mod checks for new pumps, outlets and pipe grids every few seconds of game time, so a pump that joins the network through a road is picked up without any action from you.
- **No capacity limit.** It handles any output, including the 1,000,000 m³/month unique buildings.

![Export water without an outside connection](Properties/Screenshots/01-export-water-without-connection.jpg)

![Separate grids](Properties/Screenshots/02-separate-grids.jpg)

![To remove the need of importing on separate grids](Properties/Screenshots/03-to-remove-the-need.jpg)

![Linked grids won't import](Properties/Screenshots/04-linked-grids-wont-import.jpg)

![It'll automatically import as well!](Properties/Screenshots/05-automatic-import.jpg)

## Options

In **Options → Automatic Sewage and Water Export**:

- **Enable automatic export:** turn the mod on or off. Turning it off removes every connection the mod made. Real outside connections you built are not affected.
- **Refresh connections:** removes every connection the mod made and makes them again. Use it if a network stops exporting.

## Removing the mod

The connections the mod makes are saved with your city. Before you uninstall it, turn off **Enable automatic export**, let the game run for a moment, and save. The city then has no trace of the mod.

## Compatibility

- Works next to real outside pipe connections. Grids that already have one are left alone.
- Doesn't change any game files or prefabs. It only adds connections to the water network.

## Feedback

Bug reports and suggestions are welcome in the [forum thread](https://forum.paradoxplaza.com/forum/threads/automatic-water-and-sewage-export-import-thread.1956156/).

## Building from source

Requires the .NET SDK and an installed copy of Cities: Skylines II.

```
dotnet build -c Release
```

If the game isn't in the default Steam folder, pass `-p:GamePath="path to Cities Skylines II"` or create `LocalPaths.props` next to the project file (see the comment in `AutomaticWaterExport.csproj`). The mod's files are collected in `dist/AutomaticWaterExport/`.

To test a build in the game, add `-p:DeployLocal=true`, which also copies it to the game's local Mods folder.

## License

[GNU General Public License v3.0](LICENSE)
