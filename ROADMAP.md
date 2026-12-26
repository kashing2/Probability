# Roadmap

In order:

1. Compile with Xcode in CI and fix what it finds. Get the unit and UI tests green.
2. Install on one iPhone. Check camera, weapon position, training and temperature.
3. Two phones: pairing, card range, hit accuracy, latency, reconnecting.
4. Tune tracking and performance values from those measurements.
5. Four or more phones, all modes, 10-minute matches.

Later, if play shows they are needed:

- Host migration when the host leaves.
- Direction of damage for attackers outside the camera view. This needs shared positions between
  phones.
- Better 3D models and recorded sounds.
- Obstacle checks on phones without LiDAR.
