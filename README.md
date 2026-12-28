# DarkMode for mpv

Turns white slides and whiteboards dark while a video plays. White becomes
near-black and black text becomes light. Coloured text, buttons, code windows,
drawings and the presenter's video keep their own colours.

Press **D** (Shift+d) to toggle it. It is off when mpv starts.

| Before | After |
| --- | --- |
| ![Slide with a white background](screenshots/slides-before.jpg) | ![The same slide in dark mode](screenshots/slides-after.jpg) |
| ![Whiteboard drawing on white](screenshots/whiteboard-before.jpg) | ![The same drawing in dark mode](screenshots/whiteboard-after.jpg) |

## Install

```sh
git clone https://github.com/magnacore/MpvDarkMode.git ~/.config/mpv/scripts/DarkMode
```

Then restart mpv. If you already have a copy elsewhere, link it instead by
running this inside it:

```sh
ln -s "$PWD" ~/.config/mpv/scripts/DarkMode
```

To try it without installing:

```sh
mpv --script=/path/to/DarkMode video.mkv
```

It needs mpv with `vo=gpu` (the default) or `vo=gpu-next`.

## Options

Create `~/.config/mpv/script-opts/darkmode.conf`. These are the defaults:

```ini
key=D
enabled=no
# What white turns into: 0 is pure black.
background=0.09
# What black text turns into: 1 is pure white.
text=0.90
```

You can also bind the toggle in `input.conf`:

```
Ctrl+d script-binding DarkMode/toggle
```

## How it works

`main.lua` builds a GPU shader from `shaders/darkmode.glsl`, saves it in mpv's
cache folder and switches it on and off. For every frame the shader:

1. Works out the colour of the page, white or cream, from large even areas.
2. Finds the page: areas of that colour, plus the text and lines on them.
3. Leaves everything else alone: webcam, photos, code windows, buttons.
4. On the page, works out how much ink covers each pixel and puts the same ink
   on a dark page. Smooth text edges stay smooth.

It runs at the video's own resolution, before scaling. Frames with no
page are passed through unchanged.

## Limits

- A webcam picture with a large, evenly white area, such as an overexposed
  wall, can be mistaken for a page.
- Large black letters that touch something else, such as a text selection or a
  toolbar, can stay partly black.
- Shaded grey objects in drawings can come out patchy.
- White areas fully enclosed in a drawing may stay white.
- At 360p, bold titles and an occasional word can show rough edges.
- It costs about 15 ms per 1080p frame on an integrated Radeon (Barcelo).
  That is fine for 30 fps video, but 60 fps video drops some 5 to 10 frames
  per second there.

## Branches

This repo follows gitflow. `main` holds releases, each with a version tag.
Work starts from `develop` in a `feature/` branch and merges back there.

## License

GPL version 2 or later, the same as mpv. See [LICENSE](LICENSE).
