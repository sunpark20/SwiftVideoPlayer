# SwiftVideoPlayer

An iOS 17+ SwiftUI player built on AVPlayer. The host owns the player, queue, audio session and playback lifetime.

## Screenshots

<table>
  <tr>
    <td width="21%"><img src="Screenshots/player-portrait.jpg" alt="Portrait video library and download controls" width="100%"></td>
    <td width="79%"><img src="Screenshots/player-landscape.jpg" alt="Landscape video playback controls" width="100%"></td>
  </tr>
</table>

## Installation

Add https://github.com/sunpark20/SwiftVideoPlayer.git to Xcode's package dependencies and select the SwiftVideoPlayer library.

```swift
import AVFoundation
import SwiftUI
import SwiftVideoPlayer

struct Movie: View {
    let player: AVPlayer

    var body: some View {
        VideoPlayerView(player: player)
            .aspectRatio(16 / 9, contentMode: .fit)
            .onDisappear { player.pause() }
    }
}
```

Tap the controls to play, pause, skip ten seconds, change speed or open the full-screen view.
Drag horizontally to seek. Drag vertically on the left to change screen brightness or on the right to change system volume. Closing the view leaves the chosen brightness in place. Volume adjustment uses MPVolumeView and requires a device.

For custom controls use PlayerSurface, PlayerSurfaceView and PlayerGestureMath independently. The token parameter lets a host trigger reattachment of an existing surface when switching containers.

## Testing

Open Package.swift in Xcode, select an iPhone simulator and run Product → Test. The tests cover bounded seeking and speed calculations.
