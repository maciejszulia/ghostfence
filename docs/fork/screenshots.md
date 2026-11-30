# Screenshots

The screenshots show places where Ghostfence's A-Life and emission happen. They were taken on 2026-11-30
with the released Brutal Morrowind 0.3.3 engine (the landscape is the same in Ghostfence), Morrowind with a
vanilla-style mod list, software rendering (Mesa llvmpipe) at 1280x720, without sound.

| Image | Place | Exterior cell |
|---|---|---|
| ![Balmora](img/screen-balmora.jpg) | Balmora and the Odai river | Balmora (-3, -2) |
| ![Seyda Neen](img/screen-seyda-neen-strider.jpg) | The silt strider (travel service) of Seyda Neen | Seyda Neen (-2, -9) |
| ![Ghostgate](img/screen-ghostgate.jpg) | Ghostgate and the Ghostfence barrier, the safe edge of the emission zone | Ghostgate (2, 4) |
| ![Red Mountain in blight weather](img/screen-red-mountain-blight.jpg) | Inside the Ghostfence, Red Mountain region, in the game's Blight weather (forced with `ChangeWeather "Red Mountain Region" 7`). The emission forces the same weather during its warning phase | (2, 5) |

## How the screenshots were taken

The game ran on a virtual X display (Xvfb), never on the desktop, with a copy of the game configuration
and without saves:

1. Start the game on the virtual display:
   `xvfb-run -n 199 -s '-screen 0 1280x720x24' brutalmorrowind --skip-menu --no-sound --start "<cell>"`
   inside the same `bwrap` sandbox as the normal start script, with `HOME` pointing at the configuration copy.
2. Wait 110 seconds for the cell to load (software rendering).
3. Open the console with `xdotool key grave` on the virtual display and type the commands, one per line:

   ```text
   tgm
   set gamehour to 8
   ChangeWeather "<region>" 0
   set timescale to 300
   player->position <x> <y> <z> <angle>
   ```

   The position comes from object references in `Morrowind.esm`, for example the Balmora bridges
   `ex_hlaalu_bridge_01` and the Seyda Neen silt strider `a_siltstrider`.
4. Close the console with Escape, wait 45 seconds for the weather change, then capture the display:
   `ffmpeg -f x11grab -video_size 1280x720 -i "$DISPLAY" -frames:v 1 out.png`.
5. Convert to JPEG (`ffmpeg -i out.png -q:v 4 out.jpg`) so that each image stays below 400 KB.
