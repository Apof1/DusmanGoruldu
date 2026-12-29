<p align="right"><a href="README.md"><img src="docs/dil/tr-off.svg" height="30" alt="Türkçe"></a> <a href="README.en.md"><img src="docs/dil/en-on.svg" height="30" alt="English"></a></p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/kapak-en-dark.svg">
  <img src="docs/kapak-en-light.svg" alt="Target Tracker. A camera finds the target, two servos point a laser at it." width="100%">
</picture>

# Vision based target tracking and laser pointing system

A fixed camera sees the target, the computer works out where it is, and an Arduino turns a laser toward it with two servos.
An LCD shows the target's coordinates, distance and state; LEDs and a buzzer signal the state.

## 1. How it works

```mermaid
flowchart LR
    K[Camera] -- USB --> B[Computer<br>Python + OpenCV]
    B -- "~30 packets a second<br>USB serial, 115200" --> A[Arduino Uno]
    A --> S[Pan and tilt servos]
    A --> Z[Laser]
    A --> L[LEDs, buzzer]
    A --> E[16x2 LCD]
    H[HC-SR04<br>optional] --> A
```

On every frame the computer does four things: finds the target (colour, ArUco, person or motion), filters the position and predicts a little ahead, turns pixels into servo angles using the calibration, and decides the state.

```mermaid
stateDiagram-v2
    [*] --> SEARCH
    SEARCH --> TRACK: target seen
    TRACK --> LOCK: followed for 0.6 s and the servo has arrived
    LOCK --> TRACK: target moved
    TRACK --> SEARCH: target unseen for 0.4 s
    LOCK --> SEARCH: target unseen for 0.4 s
```

<p align="center"><img src="baglanti_semasi.svg" alt="Wiring diagram (labels in Turkish)" width="90%"></p>

The split is deliberate: the heavy work (vision, decisions) runs on the computer, the timing-sensitive work (servo pulses, LED and buzzer rhythm, LCD) on the Arduino. The Arduino makes no decisions of its own, it only applies the packet it receives. The one exception is safety: if no packet arrives for 1 second it turns the laser off and centres the head.

### States

The program and the LCD use the Turkish names: ARAMA (search), TAKIP (track), KILIT (lock), SERVIS (service).

| State | When | Green LED | Red LED | Buzzer | Laser | LCD |
|---|---|---|---|---|---|---|
| ARAMA | No target | On | Off | Silent | Off | `HEDEF YOK` / `TARANIYOR...` |
| TAKIP | Target seen, servos moving | Off | Blinking | Slow beep | On | `X:320 Y:240` / `150cm TAKIP` |
| KILIT | Target followed for 0.6 s and the servo has arrived | Off | On | Fast, high beep | On | `X:320 Y:240` / `150cm KILITLENDI` |
| SERVIS | Manual mode / calibration | Blinking | Off | Silent | By command | `SERVIS MODU` / `P: 90 T: 90` |
| (no link) | No packet from the PC for 1 s | Short flash | Off | Silent | Off | `BAGLANTI YOK` |

If the target is unseen for 0.4 seconds it counts as lost; the head waits in place for 2 seconds, then returns to centre.

## 2. Parts and wiring

| Part | Arduino pin | Note |
|---|---|---|
| Pan servo (X axis) | D8 (signal) | Power: **external 5V** |
| Tilt servo (Y axis) | D9 (signal) | Power: **external 5V** |
| Laser module (3 pins: S, +, −) | D2 → S, + → external 5V, − → GND | If the module has no + pin (2 pins), wire only S and − |
| Buzzer | D7 → +, GND → − | Passive or active, both work |
| Green LED | D5 | With a 220 Ω series resistor |
| Red LED | D6 | With a 220 Ω series resistor |
| 16x2 I2C LCD | A4 → SDA, A5 → SCL, VCC → Arduino 5V, GND | Address `0x27`; if nothing shows, `0x3F` |
| HC-SR04 (optional) | D4 → TRIG, D3 → ECHO, VCC/GND → external 5V rail | On the pan-tilt head, facing the same way as the laser |

**Power:** do not feed the servos from the Arduino's 5V pin; the current they draw while moving resets the board and garbles the LCD. Use a separate 5V supply of at least 2A, join its GND with the Arduino's GND, and put a 470 to 1000 µF capacitor across the servo supply.

Breadboard layout: the **top rail** is external 5V (+) and GND (−) for the servos, the laser's − and the HC-SR04. The **bottom rail** is GND only, for the buzzer and the LED resistors. The two GND rails are joined to each other and to the Arduino's GND. The LCD is powered from the Arduino's 5V.

The wire-by-wire diagram is inside the program: the **H** key opens it in the browser (or `python hedef_takip.cmd --cikar folder` writes it out as `baglanti_semasi.svg`).

**Placement:** put the pan-tilt head with the laser right below or above the camera, as close as you can. The smaller the gap, the better the calibration holds for targets at different distances.

## 3. Setup

1. **The Arduino code is inside the program**, no Arduino IDE needed. Plug the Arduino in over USB, open the program and press **Kod yükle** (upload code) next to the board's port, or press `U`. The upload takes about 5 seconds and the program then connects to the board by itself. From a terminal: `python hedef_takip.cmd --yukle COM5` (or `--yukle oto`). On start-up the board tests itself: green and red light in turn, the laser and buzzer fire briefly, and the LCD shows `HEDEF TAKIP v1.0`. If one of these does not happen, check that part's wiring.
2. **Computer:** **double-click** `hedef_takip.cmd`. Nothing needs to be installed beforehand.
   - The file is both a Windows command file and a Python program. If the computer has no Python it first downloads Python 3.12 from python.org (about 27 MB) and installs it for that user only, without asking for administrator rights.
   - On first start the program installs the libraries it needs (OpenCV, NumPy, pyserial, Pillow; about 80 MB in total) into a `.venv` in this folder. This needs internet and takes 1 to 3 minutes. Later starts skip it.
   - If an Arduino is plugged in, it finds it. If not, a **port picker** opens and lists the computer's COM ports by name, with the ones that look like an Arduino marked. It also has **Otomatik bul** (auto find), **Yenile** (refresh) and **Simülasyon** buttons.
   - In simulation the vision runs and the servo, laser and LED commands are only shown on screen.
   - It also runs from a terminal (if Python is installed):

   ```powershell
   python hedef_takip.cmd                  # normal start
   python hedef_takip.cmd --port COM5      # give the Arduino port by hand
   python hedef_takip.cmd --sim            # without an Arduino
   python hedef_takip.cmd --camera 1       # external USB camera
   python hedef_takip.cmd --aruco-yaz tag.png   # make a printable ArUco tag
   python hedef_takip.cmd --yukle COM5     # upload the Arduino code without opening the interface
   python hedef_takip.cmd --cikar files    # write out the Arduino code (.ino/.hex) and the diagram (.svg)
   ```

### Interface

The camera picture is on the left (with the target box and the aiming cross), the information panel on the right:

- **State** and an on-screen twin of the Arduino's green and red LEDs
- Target coordinates, distance (camera estimate and HC-SR04 value), servo angles
- Link (COM port or simulation), calibration status, laser and sound, FPS
- The list of modes and keys; the active mode is highlighted and modes can be clicked

### Keys

| Key | Function |
|---|---|
| `1` | Colour mode (ball, balloon). Pick the colour from the strip under the camera |
| `R` / `G` / `B` | Preset colour: red / green / blue |
| `T` | Pick a colour from the picture (eyedropper) |
| `P` | Choose the Arduino port / reconnect |
| `U` | Upload the code to the Arduino |
| `H` | Open the wiring diagram in the browser |
| `2` | ArUco mode: a printed tag |
| `3` | Person mode (laser off by default, see Safety) |
| `4` | Motion mode: anything that moves |
| `0` | Manual mode: move the servos with `W A S D` (Shift for 5° steps) |
| `C` | Automatic calibration (needs the Arduino), `X` deletes the calibration |
| `K` | Focal length measurement (for distance accuracy) |
| `V` | **Fire:** the laser flashes 3 times (the buzzer sounds too). This also happens by itself on every new lock |
| `L` / `M` | Laser on and off / mute the buzzer |
| `Space` | Emergency stop (laser off, tracking stops) |
| `F` | Full screen on and off |
| `Q` | Quit |

## 4. First run, in order

1. In **manual mode (`0`)** move the servos. With the laser pointing at the middle of the camera's view, write the Pan/Tilt values shown on screen into `pan_center` / `tilt_center` in the `Config` section of `hedef_takip.cmd`. Write the mechanical end stops into `pan_min/max` and `tilt_min/max`.
2. **Calibration (`C`)**: aim the system at a flat wall or screen from the distance the target will be at. The program moves the laser to 9 points in turn, blinks it at each one to find the dot in the camera picture, and learns the mapping from pixels to angles. Where it cannot find the dot it asks you to click it. The result is saved to `kalibrasyon.json`; repeat it if the camera or the head is moved. A result with more than 2° of error is not saved.
3. **Focal length (`K`)**: in ArUco mode (`2`) hold the tag exactly 100 cm from the camera and press `K`. After that the camera's distance estimate is correct. Measure the side of the printed black square with a ruler and write it into `aruco_size_cm`, and the ball's or balloon's diameter into `color_target_cm`.
4. If tracking jitters, lower `alpha`; if it lags behind the target, raise `lead_s`.

## 5. Measuring distance: which method?

| Method | Range | Cone | For | Against |
|---|---|---|---|---|
| **Estimate from the camera** (works now) | Wherever the camera sees | None | No extra part; most accurate with ArUco | The target's real size must be known; does not work in motion mode |
| **HC-SR04** (enabled in the code) | 2 to 400 cm | Wide (about 15°+) | Cheap, simple | Measures the nearest thing in its cone, not what the laser points at; misses a small ball beyond 1 to 1.5 m; cloth absorbs the sound |
| Sharp infrared (GP2Y0A21 / A02) | 10 to 80 / 20 to 150 cm | Narrow | Narrow beam | Short range, non-linear output, sensitive to surface colour |
| VL53L1X (laser ToF) | about 4 m indoors | Adjustable, narrow | I2C (the same two wires as the LCD), small and light | Costs more than the HC-SR04 |

**Chosen:** both together. When the sensor gives a valid reading the LCD shows it (the median of the last 5); when it does not, the camera estimate is used. On the computer screen the two are shown side by side. Which one goes to the LCD is set with `distance_source` in `Config` (`auto` / `sensor` / `camera`). The system also runs with no sensor fitted. If a new sensor is to be bought, the right choice is the VL53L1X.

## 6. Safety

- The KY-008 laser module must not be pointed at eyes. **In person mode the laser is off by default**; the servos, LEDs, buzzer and LCD still work. To turn it on set `laser_on_person = True` in `Config` (the aim point is the chest, not the face).
- The Arduino turns the laser off by itself when the link drops or there is no target.
- `Space` is the emergency stop.

## 7. Protocol

PC → Arduino, one line per frame:

```
$<pan×10>,<tilt×10>,<state>,<flags>,<x>,<y>,<distance_cm>*<XOR>\n
example: $900,875,2,1,320,240,150*33
```

- `state`: 0 search, 1 track, 2 lock, 3 service
- `flags`: bit 0 laser on, bit 1 buzzer muted, bit 2 fire (on a 0→1 change the laser flashes 3 times, 220 ms apart)
- `XOR`: the XOR of the characters between `$` and `*`, so a corrupted packet cannot move a servo

Arduino → PC: `R,HEDEFTAKIP,1` on start-up; `D,<cm>` ten times a second when the HC-SR04 is enabled.

## 8. Files

| File | Contents |
|---|---|
| `hedef_takip.cmd` | The whole project in one file (Windows command file + Python program): Python install if missing, automatic library install, settings (`Config`), Arduino link, four detection methods, tracking and state machine, calibration, interface, and the uploader. The Arduino code, its compiled form (.hex) and the wiring diagram (.svg) are embedded at the bottom |
| `README.md`, `README.en.md` | This page in Turkish and English |

`--cikar folder` writes the embedded files out. If you change the Arduino code in the Arduino IDE, upload it from there; the program's own upload button sends the embedded version.

While running, the program creates `.venv/` (installed libraries) and `kalibrasyon.json` (calibration, chosen colour, focal length). Both can be deleted; the program recreates them when needed.

## 9. Known limits

- Calibration is most accurate at the distance it was made at; if the target comes much closer or goes much farther, the laser can be off by the gap between camera and laser (parallax).
- Person detection is OpenCV's built-in HOG method: it works on a standing person whose torso is visible and struggles with someone seated or half hidden.
- The "lock" decision relies on the servo's estimated position; the camera does not separately confirm that the laser dot is on the target.
