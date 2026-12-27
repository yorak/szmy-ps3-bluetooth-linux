# SZMY-POWER PS3 controller on Linux: Bluetooth connects but no input (fix)

The SZMY-POWER PlayStation 3 controller clone works by USB on Linux, but over Bluetooth it **connects and sends no button or stick input**, or its **four LEDs just keep blinking**. The pad is not broken. This repository explains why and contains a small fix.

It is for pads that show this name by USB, with the same USB ID as a genuine Sony pad (`054c:0268`):

```console
$ grep -h HID_NAME /sys/bus/hid/devices/0003:054C:0268.*/uevent
HID_NAME=SZMY-POWER CO.,LTD. PLAYSTATION(R)3 Controller
```

Other clones (Gasia, SHANWAN and so on) may have the same problem, but this has not been tested with them.

## Is this your problem?

| Symptom | Check | Cause |
|---|---|---|
| Connected, LED 1 on, `/dev/input/js0` exists, but nothing responds | `evtest` shows no events | [1](#1-the-pad-never-starts-sending) |
| Four LEDs keep blinking, never connects | `journalctl -u bluetooth` shows `device_request_pin` | [2](#2-the-pad-says-it-is-a-keyboard) |
| Plugging in the USB cable does not pair the pad | No `sixaxis: compatible device connected` in `journalctl -u bluetooth` | [3](#3-bluez-does-not-recognise-the-name) |
| BlueZ sees the pad by cable but does not keep it | `journalctl -u bluetooth` shows `Authentication attempt without agent` | [Pairing problems](#pairing-problems) |
| USB stopped working after trying Bluetooth | `dmesg` shows `controller with MAC address ... already connected` | A silent Bluetooth link is still open. Run `bluetoothctl disconnect <address>` and plug the cable in again. |

## Install

You need systemd, Python 3.8 or later, BlueZ with its `sixaxis` plugin, and root access. It does not work with kernel lockdown (often on with Secure Boot), because it reads debugfs.

**1. Allow PS3 pads in BlueZ.** In `/etc/bluetooth/input.conf`, under `[General]`:

```ini
UserspaceHID=false
ClassicBondedOnly=false
```

> **Security:** `ClassicBondedOnly=false` accepts input devices that are not bonded. PS3 pads cannot bond, so they need it, but it is less safe than the default. Someone within Bluetooth range could try to pose as an input device. Decide whether that is acceptable on your machine.

**2. Install.** Plug the pad in by USB, then:

```sh
git clone https://github.com/yorak/szmy-ps3-bluetooth-linux.git
cd szmy-ps3-bluetooth-linux
sudo ./install.sh
```

**3. Restart Bluetooth.** This briefly disconnects all Bluetooth devices:

```sh
sudo systemctl restart bluetooth
```

**4. Pair by cable.** Something has to approve the pad, or BlueZ drops it. Unplug the pad, then run `bluetoothctl` in a terminal and leave it open. Plug the pad in and answer `yes` to `Authorize service`. Your desktop's Bluetooth applet may ask instead. Check:

```console
$ bluetoothctl info <address>
        Trusted: yes
```

`Paired: no` is normal for PS3 pads. If it says `Trusted: no`, run `bluetoothctl trust <address>`. If the device is not found at all, see [Pairing problems](#pairing-problems).

**5. Restart Bluetooth once more, then connect.** The restart matters: the clone's keyboard class is corrected when Bluetooth starts. Unplug the cable and press PS. One LED should stay on:

```console
$ journalctl -u 'szmy-bt-wake@*' -n 5
... AA:BB:CC:DD:EE:FF: awake after message 1
```

From then on, just press PS. To add another pad, plug it in and run `sudo ./install.sh` again. To remove everything, run `sudo ./uninstall.sh`.

**If the LEDs start blinking again**, for example after pairing the pad again, repeat step 5.

## What is wrong, and how this fixes it

### 1. The pad never starts sending

A PS3 pad has to be told to start sending input. The kernel's `hid-sony` driver does this with feature report `f4 42 03 00 00`. The clone acknowledges it and stays silent. It starts only when an LED output report arrives on the HID **interrupt** channel (L2CAP PSM 19):

```text
a2 01 00 00 00 00 00 00 00 00 00 02
ff 27 10 00 32  ff 27 10 00 32  ff 27 10 00 32  ff 27 10 00 32
00 00 00 00 00
```

`hid-sony` does send an LED report, but on the **control** channel (header `52` instead of `a2`). The clone acknowledges that too, without starting.

**Fix:** a udev rule starts `szmy-bt-wake` on every connection. It sends the message above and checks that input arrives. It uses a raw HCI socket, because `hid-sony` also sends `hidraw` writes on the control channel. If the pad stays silent, the script disconnects it.

`hid-sony` already has a mode that uses the interrupt channel, `SHANWAN_GAMEPAD`, but turns it on only for two exact device names. Renaming the pad in BlueZ does not help: BlueZ takes the pad's own name again on every connection. A quirk in `hid-sony` would be the proper fix.

### 2. The pad says it is a keyboard

The clone announces Bluetooth class `0x540` (keyboard). Genuine pads use `0x508` (gamepad). BlueZ requires an authenticated link for keyboards and asks for a PIN, which the pad cannot answer. BlueZ decides this when it loads the stored device, so the pad may work right after pairing and stop working after a reboot.

**Fix:** a drop-in for `bluetooth.service` corrects the stored class before every start.

### 3. BlueZ does not recognise the name

The `sixaxis` plugin sets up PS3 pads by cable, but only if it knows the exact name. For `054c:0268`, BlueZ 5.82 accepts `Sony PLAYSTATION(R)3 Controller` and `SHANWAN PS3 GamePad`, not the SZMY name.

**Fix:** a udev rule changes the `HID_NAME` property that BlueZ reads.

## Pairing problems

PS3 pads are not paired by searching for them. All of this has to be in place:

1. **The pad knows your computer's Bluetooth address.** It stores one address and connects only there when you press PS. A used pad may still hold the address of a PlayStation or another computer.
2. **BlueZ has a record of the pad.** Its `sixaxis` plugin creates one when the pad is plugged in, if it recognises the name (cause 3).
3. **Something approves the pad**: `bluetoothctl` or a desktop applet, running while you plug it in. This is called an agent.
4. **BlueZ accepts pads that are not bonded**: the settings in step 1.

After approval, BlueZ writes the address into the pad and stores the record.

What happened on the test machine, according to its logs:

| Situation | Result |
|---|---|
| Address written into the pad by a separate script, no name rule | BlueZ never created a record, over two days and many plug-ins |
| Name rule added, no agent running | `setting up new device`, then `Authentication attempt without agent`; not kept |
| Name rule, agent running | Trusted within about a second |

So writing the address alone, as `sixpair` does, was not enough here.

**If the pad is trusted but never connects**, it may hold the wrong address. BlueZ skips pads it already trusts and does not check their address again. Run `bluetoothctl remove <address>`, then repeat steps 4 and 5. If that does not help, write the address with `sixpair`, which also prints the old one. The clone did accept a new address from the test machine's script (feature report `f5 00` followed by the six address bytes). BlueZ itself sends `f5 01`, and whether this clone accepts that is not confirmed.

## Installed files

| File | Purpose |
|---|---|
| `/usr/local/sbin/szmy-bt-wake` | Wakes the pad and corrects its class |
| `/etc/szmy-bt-wake.conf` | Pad addresses; all other pads are ignored |
| `/etc/udev/rules.d/90-szmy-ps3.rules` | Name for pairing, and starts the wake-up |
| `/etc/systemd/system/szmy-bt-wake@.service` | Runs the wake-up |
| `/etc/systemd/system/bluetooth.service.d/szmy-gamepad.conf` | Corrects the class before Bluetooth starts |

`install.sh` never changes `/etc/bluetooth/input.conf`. It only tells you if a setting is missing.

## What was tested

One SZMY-POWER pad on Debian 13, kernel 6.12.122, BlueZ 5.82 and a Cambridge Silicon Radio USB adapter (`0a12:0001`), in December 2026. All buttons, both sticks and the analog triggers worked, at about 69 reports per second, and the pad reconnected by itself after a Bluetooth restart.

The wake-up and the class correction were tested live with the script in this repository. `install.sh` and `uninstall.sh` were only tested in an isolated copy of the system folders. The pairing steps were not tested from scratch: on the test machine, a separate script had already written the address into the pad and acted as the agent (see [Pairing problems](#pairing-problems)).

Not tested: a reboot, rumble, several pads at once, long sessions, other distributions and other clones. Reports are welcome as issues; please include the `HID_NAME`, your BlueZ and kernel versions, and the output of `journalctl -u 'szmy-bt-wake@*'`.

## Notes for AI agents

- Confirm the `HID_NAME` and match a symptom in the table before changing anything.
- Keep an agent running (`bluetoothctl`) while the user plugs in the cable for pairing.
- Ask the user before setting `ClassicBondedOnly=false` or restarting Bluetooth. A restart disconnects their wireless keyboard too.
- The user has to plug in the cable and press PS. Success means an `awake after message` line **and** events in `evtest`; `Connected: yes` alone proves nothing.
- Do not block the pad in BlueZ or rename it. Do not install `sixad`; it is not needed.

## Earlier reports of the same problem

- [RetroPie forum: SHANWAN / PS3 controller Bluetooth setup](https://retropie.org.uk/forum/post/16743), from 2016. luetzel's output shows a clone with the same keyboard class (`0x000540`), and they note that pairing in `bluetoothctl` always asked for a key code.
- The `sixad` driver's "Gasia only" mode reportedly works with SZMY pads. It sends the `a2` message, which was the clue for this fix.
- [Kernel bug 200009](https://bugzilla.kernel.org/show_bug.cgi?id=200009): a Gasia clone that needs `hid_hw_output_report` instead of `hid_hw_raw_request`.

## License

MIT, see [LICENSE](LICENSE).
