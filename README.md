# SwingCam

DIY golf launch monitor using two iPhones: an iPhone 11 filming the ball at 240 fps (Camera mode) and a second iPhone showing TrackMan-style shot data (Display mode).

Built entirely from Windows: Swift code is written locally, GitHub Actions builds an unsigned `.ipa` on a macOS runner, and Sideloadly installs it with a free Apple ID.

## How a shot is measured

1. **Capture**: the camera phone films at 240 fps with a short shutter (1/2000 s by default) and turns each frame into a 640×360 grayscale image.
2. **Detection**: bright round blobs inside the ROI are ball candidates. A ball that sits still for 1 s arms the system. When it leaves the address, up to 15 positions of the flying ball are tracked.
3. **Calibration**: a golf ball is 42.67 mm across, so the ball radius at address gives meters per pixel in the plane of the ball. You can adjust this with a speed-scale correction under *Menu → Calibration…*.
4. **Speed and launch angle**: a straight-line fit through the tracked positions, with gravity removed and outlier points dropped. The accelerometer tells which way is up in the image, so a tilted tripod does not change the launch angle. A small drag allowance turns the average speed over the track into speed at impact.
5. **Flight**: the display phone adds the selected club and its typical spin (spin is **not measured** yet, so it is marked as estimated), then a 2D ballistic model with drag, Magnus lift and spin decay gives carry, apex, descent angle and flight time. The model is tuned against TrackMan's published PGA Tour averages.

Shots measured while the display is not connected are kept (up to 20) and sent when it reconnects.

## Camera setup

- Side-on to the target line, lens pointing at the ball, about 1–1.5 m away.
- Ball near the middle of the image height; the ball flies to the left or right.
- The ball should be roughly 6–12 px in radius. *Calibration…* shows the radius, scale, estimated camera distance and camera roll.
- Shots that go clearly toward or away from the camera read slightly wrong, because speed is measured in the plane of the ball.

## Testing without hitting balls

- *Send test shot* (camera) or *Add test shot* (display) creates simulated shots.
- *Video test…* runs the same pipeline on a 240 fps Slo-mo video from the Photos app and shows speed, launch, estimated carry and confidence for each shot.

## Development

- `scripts/test-core.ps1` builds and tests the platform-independent `SwingCore` package on Windows.
- Each push to `main` builds the app and runs all tests on GitHub Actions; `scripts/fetch-ipa.ps1` downloads the latest `.ipa`.
