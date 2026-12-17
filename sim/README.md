# Simulation Assets (`sim/`)

Custom Gazebo Harmonic worlds and models live here and are mounted inside the container at `/workspace/sim`.

The container automatically adds both folders to `GZ_SIM_RESOURCE_PATH`:

```text
/workspace/sim/models:/workspace/sim/worlds
```

## Directory Layout

- `sim/worlds/` — Custom Gazebo Harmonic `.sdf` worlds (SDF 1.9).
  - Includes `cv_arena.sdf`: a 100% offline CV test arena with a home landing pad, red/green/blue target landmarks, a yellow fly-through gate, and a secondary bullseye landing pad.
- `sim/models/` — Custom Gazebo models (e.g., AprilTags, landing pads, obstacles, or custom camera/drone rigs). Each model folder should contain a `model.config` and `model.sdf`.

## Launching a Custom World

Start PX4 SITL + Gazebo Harmonic using the built-in `cv_arena` world in Terminal 1, and start the camera/clock bridge in another terminal (`./drone bridge` auto-detects the active world and vehicle, or you can pass `--world` explicitly):

```bash
./drone px4 --world cv_arena
./drone bridge                      # auto-detects cv_arena from active PX4 session
```

To test your own world `sim/worlds/my_arena.sdf`:

```bash
./drone px4 --world my_arena
./drone bridge --world my_arena
```

Or use the all-in-one shortcut to run XRCE, PX4, Gazebo, and the bridge together:

```bash
./drone sim --world cv_arena
```

## Authoring Tips for PX4 Worlds

1. Keep the `<world name="...">` attribute equal to the filename stem (e.g., `cv_arena.sdf` uses `<world name="cv_arena">`).
2. Copy the PX4 physics, `<spherical_coordinates>`, and sensor plugins from `sim/worlds/cv_arena.sdf` so IMU, barometer, magnetometer, GPS, and RGB/Depth camera sensors initialize cleanly.
3. Reference models placed in `sim/models/<model_name>/` via `<uri>model://<model_name></uri>` — no extra path configuration needed.
