#include <Arduino.h>
#include <Adafruit_LIS3MDL.h>
#include <Preferences.h>
#include <Wire.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

const int hallPin = D8;
const int vibPin = D6;
const int tiltPin = D10;
const uint32_t REPORT_INTERVAL_MS = 25;
const uint32_t DEBOUNCE_US = 15000;
const uint32_t STOP_TIMEOUT_US = 500000;
const uint32_t FLIP_HOLD_MS = 100;
const uint32_t SAMPLE_TIMEOUT_MS = 150;
const float MIN_POSE_GAP_UT = 12.0f;
const uint32_t TILT_DEBOUNCE_MS = 12;
const uint32_t TILT_ARM_MS = 120;
const uint32_t SHAKE_MIN_OPEN_MS = 25;
const uint32_t SHAKE_MAX_OPEN_MS = 250;
const uint32_t MOTOR_SETTLE_MS = 100;

enum WandSide { UNKNOWN, BUBBLE, WORK };

struct Field {
  float x, y, z;

  Field operator-(const Field &other) const {
    return {x - other.x, y - other.y, z - other.z};
  }

  float dot(const Field &other) const {
    return x * other.x + y * other.y + z * other.z;
  }
};

struct WandPoses {
  Field bubble;
  Field work;
};

bool validPoses(const WandPoses &pair);

Adafruit_LIS3MDL magnetometer;
Preferences preferences;
WandPoses poses{};
Field pendingBubble{};
Field filteredField{};
bool sensorReady = false, storageReady = false, calibrated = false;
bool hasBubbleCapture = false, hasField = false;
uint32_t lastFieldMs = 0, candidateSinceMs = 0;
WandSide wandSide = UNKNOWN, candidateSide = UNKNOWN;

volatile uint32_t totalPulses = 0, lastPulseUs = 0, lastIntervalUs = 0;
uint32_t previousReportMs = 0, vibrationStart = 0, vibrationDuration = 0;
bool vibrating = false, discardLine = false;
bool tiltRawClosed = false, tiltClosed = false, dipArmed = false;
uint32_t tiltRawSinceMs = 0, tiltChangedMs = 0, shakeCount = 0;
uint32_t motorStoppedMs = 0;
bool motorSettling = false;
char command[64];
size_t commandLength = 0;

bool validPoses(const WandPoses &pair) {
  const Field difference = pair.work - pair.bubble;
  const float gapSquared = difference.dot(difference);
  return isfinite(gapSquared) && gapSquared >= MIN_POSE_GAP_UT * MIN_POSE_GAP_UT;
}

void capturePose(const char *line) {
  if (!hasField || millis() - lastFieldMs > SAMPLE_TIMEOUT_MS) {
    Serial.println("CAL: LIS3MDL reading unavailable. Check wiring and reset.");
    return;
  }
  if (strcmp(line, "CAL:BUBBLE") == 0) {
    pendingBubble = filteredField;
    hasBubbleCapture = true;
    Serial.println("CAL: Bubble captured. Flip, hold still, then send CAL:WORK.");
    return;
  }
  if (!hasBubbleCapture) {
    Serial.println("CAL: Send CAL:BUBBLE first.");
    return;
  }
  const WandPoses captured{pendingBubble, filteredField};
  if (!validPoses(captured)) {
    Serial.println("CAL: Poses too similar. Hold the wand fully flipped and retry CAL:WORK.");
    return;
  }
  if (!storageReady || preferences.putBytes("poses", &captured, sizeof(captured)) != sizeof(captured)) {
    Serial.println("CAL: Could not save the poses.");
    return;
  }
  poses = captured;
  calibrated = true;
  hasBubbleCapture = false;
  wandSide = candidateSide = UNKNOWN;
  Serial.println("CAL: Saved both poses.");
}

void updateWandSide(uint32_t now) {
  Field sample{};
  if (!sensorReady || !magnetometer.readMagneticField(sample.x, sample.y, sample.z)) {
    candidateSide = UNKNOWN;
    if (now - lastFieldMs > SAMPLE_TIMEOUT_MS) {
      hasField = false;
      wandSide = UNKNOWN;
    }
    return;
  }
  if (hasField) {
    const Field change = sample - filteredField;
    filteredField.x += 0.35f * change.x;
    filteredField.y += 0.35f * change.y;
    filteredField.z += 0.35f * change.z;
  } else {
    filteredField = sample;
    hasField = true;
  }
  lastFieldMs = now;
  if (!calibrated) return;

  // Project the reading onto the line between the two calibrated poses.
  const Field axis = poses.work - poses.bubble;
  const float position = (filteredField - poses.bubble).dot(axis) / axis.dot(axis);
  WandSide detected = UNKNOWN;
  if (position <= 0.25f) detected = BUBBLE;
  if (position >= 0.75f) detected = WORK;
  // Keep the current side while the wand is between poses.
  if (detected != candidateSide) {
    candidateSide = detected;
    candidateSinceMs = now;
  }
  if (detected != UNKNOWN && now - candidateSinceMs >= FLIP_HOLD_MS) {
    wandSide = detected;
  }
}

void updateTilt(uint32_t now) {
  const bool closed = digitalRead(TILT_PIN) == LOW;
  if (closed != tiltRawClosed) {
    tiltRawClosed = closed;
    tiltRawSinceMs = now;
  }

  if (motorSettling && now - motorStoppedMs >= MOTOR_SETTLE_MS) motorSettling = false;
  const bool canCountShake = !vibrating && !motorSettling;

  if (closed != tiltClosed && now - tiltRawSinceMs >= TILT_DEBOUNCE_MS) {
    const uint32_t previousStateMs = now - tiltChangedMs;
    tiltClosed = closed;
    tiltChangedMs = now;
    if (closed && dipArmed) {
      if (previousStateMs > SHAKE_MAX_OPEN_MS) dipArmed = false;
      else if (canCountShake && previousStateMs >= SHAKE_MIN_OPEN_MS) shakeCount++;
    }
  }


  if (closed && tiltClosed && now - tiltChangedMs >= TILT_ARM_MS) dipArmed = true;
  if (!tiltClosed && now - tiltChangedMs > SHAKE_MAX_OPEN_MS) dipArmed = false;
}

void IRAM_ATTR hallInterrupt() {
  uint32_t now = micros();
  if (lastPulseUs != 0) {
    uint32_t elapsed = now - lastPulseUs;
    if (elapsed < DEBOUNCE_US) return;
    lastIntervalUs = elapsed < STOP_TIMEOUT_US ? elapsed : 0;
  }
  lastPulseUs = now;
  totalPulses++;
}
void setup() {
  Serial.begin(115200);
  pinMode(vibPin, OUTPUT);
  analogWrite(vibPin, 0);
  pinMode(hallPin, INPUT_PULLUP);
  pinMode(tiltPin, INPUT_PULLUP);
  attachInterrupt(digitalPinToInterrupt(hallPin), hallInterrupt, FALLING);

  Wire.begin(D4, D5);
  Wire.setTimeOut(10);
  sensorReady = magnetometer.begin_I2C(0x1C, &Wire) || magnetometer.begin_I2C(0x1E, &Wire);
  if (sensorReady) {
    magnetometer.setDataRate(LIS3MDL_DATARATE_80_HZ);
  } else {
    Serial.println("CAL: LIS3MDL not found. Check D4/D5 and power.");
  }
  storageReady = preferences.begin("wand-flip", false);
  if (storageReady && preferences.getBytesLength("poses") == sizeof(poses)) {
    calibrated = preferences.getBytes("poses", &poses, sizeof(poses)) == sizeof(poses) && validPoses(poses);
  }
}
void loop() {
  for (int i = 0; i < 128 && Serial.available(); i++) {
    char c = Serial.read();
    if (c == '\n') {
      command[commandLength] = '\0';
      int strength, duration;
      if (!discardLine && (strcmp(command, "CAL:BUBBLE") == 0 || strcmp(command, "CAL:WORK") == 0)) {
        capturePose(command);
      } else if (!discardLine && sscanf(command, "VIB:%d,%d", &strength, &duration) == 2) {
        strength = constrain(strength, 0, 255);
        duration = constrain(duration, 0, 1000);
        if (vibrating) {
          motorStoppedMs = millis();
          motorSettling = true;
        }
        vibrating = strength > 0 && duration > 0;
        analogWrite(VIB_PIN, vibrating ? strength : 0);
        vibrationStart = millis();
        vibrationDuration = duration;
      }
      commandLength = 0;
      discardLine = false;
    } else if (c != '\r' && !discardLine) {
      if (commandLength < sizeof(command) - 1) command[commandLength++] = c;
      else discardLine = true;
    }
  }
  if (vibrating && (uint32_t)(millis() - vibrationStart) >= vibrationDuration) {
    analogWrite(vibPin, 0);
    vibrating = false;
    motorStoppedMs = millis();
    motorSettling = true;
  }
  const uint32_t nowMs = millis();
  updateTilt(nowMs);
  if (nowMs - previousReportMs < REPORT_INTERVAL_MS) return;
  previousReportMs = nowMs;
  updateWandSide(nowMs);
  noInterrupts();
  uint32_t pulses = totalPulses, last = lastPulseUs, interval = lastIntervalUs;
  interrupts();
  float rps = 0;
  if (last != 0 && interval > 0 && (uint32_t)(micros() - last) < STOP_TIMEOUT_US)
    rps = 1000000.0f / interval;
  Serial.print("rotations:"); Serial.print(pulses);
  Serial.print(",RPS:"); Serial.print(rps, 2);
  Serial.print(",side:");
  if (wandSide != UNKNOWN) {
    Serial.print(wandSide == BUBBLE ? "BUBBLE" : "WORK");
  } else {
    Serial.print(sensorReady && hasField ? (calibrated ? "WAITING" : "UNCALIBRATED") : "NO_SENSOR");
  }
  Serial.print(",dip:"); Serial.print((tiltClosed || dipArmed) ? 1 : 0);
  Serial.print(",shakes:"); Serial.println(shakeCount);
}
