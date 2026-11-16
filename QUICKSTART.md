# Quick Start Guide - Poxel.io Cheat

## Step 1: Install Tampermonkey

1. Go to [Chrome Web Store](https://chrome.google.com/webstore/detail/tampermonkey) (or your browser's extension store)
2. Click "Add to Chrome"
3. Confirm the installation

## Step 2: Load the Cheat Script

**Option A - Direct File Load:**
1. Open your browser and go to `file:///home/viktor/Documents/kobotools/poxel-cheat.user.js`
2. Tampermonkey should detect it as a userscript
3. Click "Add to Tampermonkey"

**Option B - Copy-Paste (Easier):**
1. Open the file in any text editor: `file:///home/viktor/Documents/kobotools/poxel-cheat.user.js`
2. Select all content (Ctrl+A) and copy it (Ctrl+C)
3. Go to [Tampermonkey Dashboard](https://www.tampermonkey.net/dashboard/)
4. Click the "+" button in top-right
5. Paste the code into the editor
6. Click "Save"

## Step 3: Activate & Test

1. Visit https://poxel.io
2. Wait for the game to load completely
3. Open browser console (F12) and look for: `Poxel.io Cheat loaded!`
4. Press F5 to refresh and see your config options in console

## Step 4: Configure (Optional)

Open the script in Tampermonkey dashboard, edit the `config` object:

```javascript
const config = {
    aimbot: true,           // Set to false if you want manual aiming
    aimbotSensitivity: 0.5, // Lower = more precise, higher = wilder
    speedhack: false,       // Enable with Shift key
    ESPRadius: 100,         // How big the ESP circle is
    ESPColor: '#00ff00',    // Green by default - change to red/blue/etc.
};
```

## Step 5: In-Game Controls

| Key | What It Does |
|-----|--------------|
| **Shift** + Click | Toggle speedhack (2x movement) |
| **Escape** | Toggle noclip flight mode |
| **Mouse Click** | Auto-shoot (if enabled in config) |

## Console Commands

Open F12 console and try:

```javascript
// Check if cheat is active
console.log(window.PoxelCheat); // Should show the object

// Toggle aimbot on/off
window.PoxelCheat.config.aimbot = !window.PoxelCheat.config.aimbot;

// Change ESP color to red
window.PoxelCheat.config.ESPColor = '#ff0000';

// Set super speed (5x)
window.PoxelCheat.config.speedMultiplier = 5.0;
```

## Testing Before Going Live

Start conservative:

1. Set `aimbotSensitivity: 0.2` (very subtle)
2. Set `ESPRadius: 50` (small outline)
3. Test in a match
4. Gradually increase sensitivity if needed

## Common Issues & Fixes

**"Game not loaded yet"** - Wait for the game to fully load, check console for "Game initialized!" message

**Nothing happens after clicking** - Make sure you're on `https://poxel.io/*` (check URL bar)

**Console errors** - Share the error with me and I'll fix it!

## Going Pro

Once comfortable:
- Increase aimbot sensitivity to 0.8+ for aggressive playstyle
- Try ESPRadius of 150+ for better visibility
- Combine speedhack + noclip for insane combos

---

**Ready?** Open the file, add to Tampermonkey, and dominate poxel.io! 🎮
