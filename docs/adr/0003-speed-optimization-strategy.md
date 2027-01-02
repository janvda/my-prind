# Speed optimization through motion calibration, adaptive meshing, and volumetric limits on stock hardware

We decided to accelerate printing on the Ender-3 V2 Neo through firmware tuning, manual resonance calibration, and slicer optimizations on stock hardware, rather than investing in hardware upgrades such as accelerometers, high-flow hotends, or direct-drive extruders.

Kinematic ceilings in `printer.cfg` are raised to `max_velocity: 250` mm/s and `max_accel: 3000` mm/s². Ringing is mitigated by manual Input Shaping tuning towers measured with calipers, while corner bulging is compensated by tuning Pressure Advance for the Bowden extruder. Melt capacity is governed by enforcing a Maximum Volumetric Flow limit in the slicer profile rather than hardcoding arbitrary linear speeds. Pre-print delay is minimized by enabling `[exclude_object]` and object processing in Moonraker to support native `BED_MESH_CALIBRATE ADAPTIVE=1`.

## Measured Calibration Baseline (2027-01-02)

- **Input Shaping**: $f_x = 34.1$ Hz (`mzv`), $f_y = 20.0$ Hz (`mzv`) measured from resonance tuning tower.
- **Pressure Advance**: $\text{PA} = 1.142$ (with `pressure_advance_smooth_time: 0.040`) measured at $Z = 57.1$ mm on PA tower test (`FACTOR=0.020`).
- **Kinematics**: `max_velocity: 250` mm/s, `max_accel: 3000` mm/s².

## Consequences

- Resonance frequencies for X and Y must be recalculated via manual test prints whenever belt tension or toolhead mass changes.
- Slicer profiles must enable object labeling and define feature-specific velocities and accelerations (quality-tuned outer perimeters vs. speed-optimized infill and travel).
- Infill patterns default to continuous high-speed paths (e.g. Cross-Hatch or Adaptive Cubic) with a 0.45 mm line width (0.50 mm on infill) to maximize volumetric deposition.
- The `START_PRINT` macro dynamically restricts bed mesh probing to the model footprint, eliminating full 5×5 grid probing on small prints while maintaining the policy of not persisting stale meshes.
