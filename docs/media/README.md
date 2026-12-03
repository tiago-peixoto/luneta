# Website media

The images show Luneta's `PanelView`, `MarqueeView` and `CommentComposer` rendered from the app's code.
The neutral Field Notes page is invented artwork drawn by the rendering test.
No desktop, screen capture, saved user session or permission prompt is involved.
The test writes its session under the scratch directory and uses a private clipboard.
It never launches the app or displays its windows.

## Regenerate

On macOS with the project's build tools and FFmpeg installed, run this command from the repository root:

```sh
scripts/render-website-media.sh /tmp/luneta-website-media
```

The script runs the opt-in `WebsiteMediaTests` test and copies three generated files here.
Ordinary `swift test` runs skip the renderer.
Keep the scratch directory outside the repository.
Review the output after changes to the app's views.

- `still.png`: 1440 × 900, with an overall note and two annotations.
- `clip-poster.png`: 1200 × 900, with a selected region and its comment.
- `workflow.mp4`: 1200 × 900, nine seconds, H.264, no audio track.

The clip selects a region, enters a comment, saves the annotation and copies the prompt.
The page shows the poster until the visitor presses Play.
Native playback controls allow pausing, seeking and fullscreen playback.
Nothing starts automatically, including when `prefers-reduced-motion` is enabled or JavaScript is disabled.

## Rendering references

[Apple's `cacheDisplay(in:to:)` documentation](https://developer.apple.com/documentation/appkit/nsview/cachedisplay%28in%3Ato%3A%29) describes drawing a view and its descendants into a bitmap.
The renderer composites the marquee separately because its transparent selection must reveal the invented background.
It waits for the panel's text transition before holding the copy confirmation.
[FFmpeg's image sequence documentation](https://ffmpeg.org/ffmpeg-formats.html#image2) describes the numbered frames used to encode the video.
