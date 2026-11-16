# Poxel.io Cheat Suite

Advanced Tampermonkey userscript for poxel.io with aimbot, ESP, speedhack, and more.

## Installation

1. Install [Tampermonkey](https://www.tampermonkey.net/) browser extension
2. Open the script in your browser: `file:///home/viktor/Documents/kobotools/poxel-cheat.user.js`
3. Click "Add to Tampermonkey"
4. Visit https://poxel.io to activate

## Features

- **Aimbot**: Auto-adjusts aim with configurable sensitivity
- **ESP**: Draws player outlines and hitboxes on canvas
- **Speedhack**: Multiplies movement speed (toggle with Shift key)
- **Noclip**: Toggle flight mode (press Escape)
- **Auto-shoot**: Automatic shooting on click

## Controls

| Key | Action |
|-----|--------|
| `Shift` + Click | Enable/Disable Speedhack |
| `Escape` | Toggle Noclip |
| Mouse Click | Auto-shoot (if enabled) |

## Configuration

Edit the `config` object in the script:

```javascript
const config = {
    aimbot: true,           // Enable aimbot
    aimbotSensitivity: 0.5, // Aim sensitivity (lower = more precise)
    speedhack: false,       // Enable speedhack
    speedMultiplier: 2.0,   // Speed multiplier
    esp: true,              // Enable ESP
    ESPRadius: 100,         // ESP circle radius
    ESPColor: '#00ff00',    // ESP color (hex)
    noclip: false,          // Enable noclip
    autoShoot: false,       // Auto-shoot on click
    fov: 90,                // Field of view
};
```

## Usage Tips

1. Start with low sensitivity for aimbot to avoid jittering
2. Use ESPRadius ~50-100 for good visibility without being too obvious
3. Toggle speedhack with Shift key when you want bursts of speed
4. Press Escape to toggle noclip flight mode

## Future Enhancements

- [ ] Wallbang (shoot through walls)
- [ ] Radar/Minimap
- [ ] Recoil control
- [ ] Auto-duck/walk-crouch
- [ ] Custom skins/colors
- [ ] Anti-detect headers
- [ ] Packet manipulation

## Troubleshooting

If the cheat doesn't work:

1. Check console for errors (F12)
2. Ensure game is fully loaded before activating
3. Try refreshing the page
4. Check if `window.game` exists in console

## License

MIT - Feel free to modify and distribute!
