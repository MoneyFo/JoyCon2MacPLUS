#pragma once
#include <vector>
#include <utility>
#include <cstdint>

enum class JoyConSide { Left, Right };
enum class JoyConOrientation { Upright, Sideways };
enum class GyroSource { Both, Left, Right };

// Button masks — copied from joycon2cpp/testapp/src/JoyConDecoder.cpp.
// ExtractButtonState returns a 24-bit state packed from 3 bytes of the BLE
// input report (byte offset depends on side; see the .cpp implementation).
// These masks are meant to be applied against the value returned by
// ExtractButtonState(buffer, side).

// Left Joy-Con
constexpr uint32_t BTN_LEFT_DOWN    = 0x000001;
constexpr uint32_t BTN_LEFT_UP      = 0x000002;
constexpr uint32_t BTN_LEFT_RIGHT   = 0x000004;
constexpr uint32_t BTN_LEFT_LEFT    = 0x000008;
constexpr uint32_t BTN_LEFT_SRL     = 0x000010;
constexpr uint32_t BTN_LEFT_SLL     = 0x000020;
constexpr uint32_t BTN_LEFT_L       = 0x000040;
constexpr uint32_t BTN_LEFT_ZL      = 0x000080;
constexpr uint32_t BTN_LEFT_MINUS   = 0x000100;
constexpr uint32_t BTN_LEFT_L3      = 0x000800;
constexpr uint32_t BTN_LEFT_CAPTURE = 0x002000;

// Right Joy-Con
constexpr uint32_t BTN_RIGHT_Y      = 0x000100;
constexpr uint32_t BTN_RIGHT_X      = 0x000400;
constexpr uint32_t BTN_RIGHT_B      = 0x000200;
constexpr uint32_t BTN_RIGHT_A      = 0x000800;
constexpr uint32_t BTN_RIGHT_SRR    = 0x001000;
constexpr uint32_t BTN_RIGHT_SLR    = 0x002000;
constexpr uint32_t BTN_RIGHT_R      = 0x004000;
constexpr uint32_t BTN_RIGHT_ZR     = 0x008000;
constexpr uint32_t BTN_RIGHT_PLUS   = 0x000002;
constexpr uint32_t BTN_RIGHT_R3     = 0x000004;
constexpr uint32_t BTN_RIGHT_HOME   = 0x000010;
// Chat / "C" button introduced on Switch 2 Right Joy-Con.
// joycon2cpp uses this bit to toggle optical-mouse mode.
constexpr uint32_t BTN_RIGHT_CHAT   = 0x000040;

struct StickData {
    int16_t x;
    int16_t y;
    uint8_t rx;
    uint8_t ry;
};

struct MotionData {
    float gyroX, gyroY, gyroZ;      // degrees/second
    float accelX, accelY, accelZ;   // G-force
};

struct MouseData {
    int16_t deltaX;
    int16_t deltaY;
    uint16_t distance;  // IR distance to surface
};

struct BatteryData {
    float voltage = 0.0f;      // volts
    float current = 0.0f;      // milliamps
    float temperature = 0.0f;  // controller sensor, celsius
    float percentage = -1.0f;  // estimated from voltage; negative if unavailable
    uint8_t chargeStatus = 0;   // raw protocol value; semantics are not yet known
    bool voltageValid = false;
    bool currentValid = false;
    bool temperatureValid = false;
};

// Button extraction
uint32_t ExtractButtonState(const std::vector<uint8_t>& buffer);
uint32_t ExtractButtonState(const std::vector<uint8_t>& buffer, JoyConSide side);

// Joystick decoding
StickData DecodeJoystick(const std::vector<uint8_t>& buffer, JoyConSide side, JoyConOrientation orientation);

// Stick tuning. `deadzone` is a fraction of full travel (clamped 0...0.5);
// `sensitivity` multiplies the built-in gain (clamped 0.25...3, 1 = default).
void SetStickTuning(float deadzone, float sensitivity);
float GetStickDeadzone();
float GetStickSensitivity();
// Discards the learned stick centres so they are measured again.
void ResetStickCalibration();

// Motion decoding (IMU)
//
// Gyro scale: the Joy-Con 2 IMU (ICM-42670-P) runs at its +/-2000 deg/s
// range, 16.4 counts per deg/s. The decoder used to follow joycon2cpp's
// "48000 = 360 deg/s", which read every rotation about 8x too slow; a
// tilt recording (gravity direction in the accelerometer vs. integrated gyro)
// confirmed the larger scale on 2026-12-14.
constexpr float kGyroDegreesPerSecondPerCount = 2000.0f / 32768.0f;
// True scale divided by the old one (~8.14). Thresholds and gains that were
// tuned by feel under the old scale are multiplied by this so they behave
// exactly as before.
constexpr double kGyroLegacyScaleRatio = (2000.0 / 32768.0) / (360.0 / 48000.0);

MotionData DecodeMotion(const std::vector<uint8_t>& buffer, JoyConSide side);

// Optical mouse sensor
MouseData DecodeMouse(const std::vector<uint8_t>& buffer);
std::pair<int16_t, int16_t> GetRawOpticalMouse(const std::vector<uint8_t>& buffer);

// Battery and temperature
BatteryData DecodeBattery(const std::vector<uint8_t>& buffer);

// Analog triggers (Joy-Con 2 specific)
std::pair<uint8_t, uint8_t> DecodeAnalogTriggers(const std::vector<uint8_t>& buffer);

// Joy-Con player LEDs: byte 8 of BLEManager's 0x09 command, bits 0..3 = the four LEDs.
// Nintendo convention: player N lights the first N LEDs (1 = 0x01, 2 = 0x03, 3 = 0x07, 4 = 0x0F).
inline uint8_t JoyConLEDMaskForPlayer(int player) {
    if (player < 1) return 0x01;
    if (player > 4) player = 4;
    return static_cast<uint8_t>((1u << player) - 1u);
}

// DualSense player LEDs (output report, 5 bits left to right) as SDL/Linux write them:
// P1 0x04, P2 0x0A, P3 0x15, P4 0x1B. Returns 0 for "no player" (all off).
inline int DualSensePlayerFromLEDMask(uint8_t mask) {
    mask &= 0x1F;
    switch (mask) {
        case 0x00: return 0;
        case 0x04: return 1;
        case 0x0A: return 2;
        case 0x15: return 3;
        case 0x1B: return 4;
        default: break;
    }
    int lit = 0;   // unknown pattern: count the lit LEDs
    for (uint8_t m = mask; m; m &= m - 1) ++lit;
    return lit > 4 ? 4 : lit;
}

// 0 = the host turned the LEDs off; callers keep their own default then.
inline uint8_t JoyConLEDMaskFromDualSense(uint8_t dualSenseMask) {
    const int player = DualSensePlayerFromLEDMask(dualSenseMask);
    return player ? JoyConLEDMaskForPlayer(player) : 0;
}

// Joy-Con LED mask for one player given what the host wrote to DualSense 1 and 2.
// macOS writes the "player 1" pattern (0x04) to every DualSense, so on pad 2 that pattern only
// counts as a game's choice when pad 1 was given another player; otherwise pad 2 keeps "player 2".
inline uint8_t JoyConLEDMaskForPad(int player, uint8_t hostMask1, uint8_t hostMask2) {
    int hostPlayer = DualSensePlayerFromLEDMask(player == 2 ? hostMask2 : hostMask1);
    if (player == 2 && hostPlayer == 1 && DualSensePlayerFromLEDMask(hostMask1) <= 1) hostPlayer = 0;
    return JoyConLEDMaskForPlayer(hostPlayer ? hostPlayer : player);
}
