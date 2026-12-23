# Avatar assets

The page runs locally. Flutter supplies the model bytes on native platforms. On web, `index.html?model=donut-chan` loads Donut-Chan from the page directory. The default is `pixiv-sample`.

The avatar starts in full-body framing. Send `{"v":1,"type":"setFraming","mode":"half"}` to switch to half-body framing or use `"mode":"full"` to switch back. A message sent before the model loads sets the framing for the first frame.

Send `{"v":1,"type":"setBody","body":{"build":110,"legs":104,"arms":100,"shoulders":108,"head":96}}` to change body proportions. Include all five integer fields. The ranges are `build` 85–120, `legs` 88–112, `arms` 90–112, `shoulders` 90–115, and `head` 85–115. Set every field to `100` to restore the original proportions. The avatar applies the latest value on the next pose, or during loading if the message arrives early. Clothes, hair, and hit areas follow the new shape, and clips continue playing. Camera reframing waits for the active clip to finish.

Send `{"v":1,"type":"setColors","colors":{"hair":"#8844cc","eyes":"#1A9FFF"}}` to recolor model parts. Both models support `hair`, `eyes`, and `shoes`. The pixiv sample also supports `top` and `bottom`. Donut-Chan also supports `accessory`, `dress`, `bows`, `socks`, and `plasters`. Each message replaces the full color state. Omitted parts use their original textures, and `"colors":{}` resets all parts. Colors received during loading apply before the first frame. Later updates apply at most once per 100 ms using the latest message.

Send `{"v":1,"type":"setOutfit","items":["donut-chan:outfit","donut-chan:shoes","donut-chan:plasters"]}` to dress Pixiv Sample in Donut-Chan items. The list replaces the full outfit and accepts up to three distinct IDs. The outfit replaces the default top and bottom, the shoes replace the default shoes, and the plasters add to the base model. Use `"items":[]` to restore the original outfit. Outfit changes reapply the current colors immediately, including `dress`, `bows`, `shoes`, and `plasters` on borrowed items.

The Donut-Chan outfit masks covered torso triangles on Pixiv Sample, including their outlines, and removing the outfit restores the original body.

Web fetches the bundled donor when an outfit is first requested. On native, send `{"v":1,"type":"loadDonorChunk","model":"donut-chan","i":0,"n":1,"b64":"..."}` for each chunk of the donor VRM. Use zero-based indices, a consistent total chunk count, and independently encoded base64 chunks. Send the donor once per page. The page buffers early chunks until the base model is ready. Donor errors are reported with `{"v":1,"type":"error","code":"outfit","message":"..."}`, and the base avatar continues rendering.

The motion wire contract accepts `{"v":1,"type":"setMotionLevel","level":"moderate"}` and `{"v":1,"type":"playMotion","id":"dance"}`. Levels are `still`, `moderate` (default), and `lively`. Clip IDs are `cheer`, `dance`, `clap`, `wave`, `stretch`, `think`, `shrug`, and `headInHands`. At `still`, only an explicit try request can play a clip. Reduced motion suppresses all clips.

A second nearby body tap emits `{"v":1,"type":"interaction","kind":"doubleTap"}` and requests a dance at `moderate` or `lively`. Playback emits `{"v":1,"type":"motion","state":"started","id":"dance"}` when fading in and reports `finished` or `cancelled` after fading out. Host `setReducedMotion` and the OS motion preference both suppress playback.

esbuild embeds the eight VRMA files in the bundle. On first request for the loaded model, the runtime retargets and smooths the humanoid rotations and vertical hips translation while preserving the first and last poses and clip duration. It checks the smoothed motion at 10 Hz for each framing mode and attenuates wide or high arm motion when needed. Bounds adjustments and clip failures emit a non-fatal `motion` error. Clips fade in over 0.45 s and out over 0.55 s, with a lighter breathing motion during playback. Springs ease head pitch, tilt, sway, bounce, and drag yaw. Rendering uses evenly spaced display callbacks, targeting 60 fps during active motion and 30 fps at rest or with reduced motion enabled.

### Authoring the motion clips

Use Blender 4.2 or newer with the VRM add-on enabled in Blender's preferences. Run these commands from the repository root on macOS. Set `AVATAR_TEST_STAGING` to the staging directory containing `avatar-deps/node_modules` and `deps-hook.mjs`.

```sh
/Applications/Blender.app/Contents/MacOS/Blender --background \
  --python tools/avatar/motions/author_clips.py -- \
  --model assets/avatar/pixiv-sample.vrm --out tools/avatar/motions
AVATAR_TEST_STAGING=/path/to/staging-directory
REQUIRE_MOTIONS=1 DEPS_NODE_MODULES="$AVATAR_TEST_STAGING/avatar-deps/node_modules" \
  NODE_OPTIONS="--import $AVATAR_TEST_STAGING/deps-hook.mjs" \
  node --test tools/avatar/test/motions.test.js
```

The script prints the size of each exported clip. Run the export twice with the same Blender and add-on versions and compare the file hashes. Render and review a peak pose from each clip before integration. The Node test checks the VRMA format, humanoid tracks, durations, and size budgets. Without `REQUIRE_MOTIONS=1`, it skips missing files and still validates available clips.

### Rebuilding the avatar bundle

The bundle pins three.js `0.187.0`, `@pixiv/three-vrm` and `@pixiv/three-vrm-animation` at `3.5.5`, and esbuild `0.25.10`. Rebuilding requires Node.js 20 or newer and Python 3. The tests use Node.js 20.6 or newer to resolve Three from the staging directory. Texture optimization uses macOS `sips`.

With a staged dependency directory `DEPS` containing `node_modules`, `Twist.vrm`, and `Donut-Chan.vrm`, run from the repository root.

```sh
export DEPS=/path/to/avatar-deps
node --test tools/avatar/test/
python3 -I -B tools/avatar/build.py --deps "$DEPS"
python3 -I -B tools/avatar/optimize_vrm.py optimize "$DEPS/Twist.vrm" assets/avatar/pixiv-sample.vrm --thumbnail-out assets/avatar/pixiv-sample.png
python3 -I -B tools/avatar/optimize_vrm.py optimize "$DEPS/Donut-Chan.vrm" assets/avatar/donut-chan.vrm --thumbnail-out assets/avatar/donut-chan.png
python3 -I -B tools/avatar/optimize_vrm.py check assets/avatar/pixiv-sample.vrm --source "$DEPS/Twist.vrm" --max-bytes 6000000
python3 -I -B tools/avatar/optimize_vrm.py check assets/avatar/donut-chan.vrm --source "$DEPS/Donut-Chan.vrm" --max-bytes 10000000
```

The optimizer defaults to a 1024 px limit for textures and a 256 px limit for thumbnails.

For an online bundle rebuild, omit `--deps` to install the pinned npm dependencies into a temporary directory.

- Save the original VRM1_Constraint_Twist_Sample as `Twist.vrm`. Its SHA-256 is `12c2b97e95e700783a6a550dc0eee2d7880aeedccef9ae67bc4c5a2f0f2631a2`. [Original model](https://raw.githubusercontent.com/vrm-c/vrm-specification/master/samples/VRM1_Constraint_Twist_Sample/vrm/VRM1_Constraint_Twist_Sample.vrm)
- Save Donut-Chan by Kana Fuyuko (Public Domain) as `Donut-Chan.vrm`. Its SHA-256 is `e8637e8134ccba06d3751b3ed79d3f04e03a0061e4bc9012e247ec1d53d2ae58`. [BOOTH item 5975245](https://booth.pm/en/items/5975245)

`VRM1_Constraint_Twist_Sample` (c) 2022 pixiv Inc. is distributed under the VRM Public License 1.0. three.js, @pixiv/three-vrm, and @pixiv/three-vrm-animation are distributed under the MIT license. See [asset licenses](../../assets/avatar/LICENSES.md).
