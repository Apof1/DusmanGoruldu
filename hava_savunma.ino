#include <Servo.h>

#define ENABLE_TILT true

const int PAN_PIN   = 8;  // Yatay (X) servo
const int TILT_PIN  = 9;  // Dikey (Y) servo
const int LASER_PIN = 2;  // KY-008 Lazer S bacağı

const int PAN_SAFE_MIN  = 0;
const int PAN_SAFE_MAX  = 180;
const int TILT_SAFE_MIN = 25;
const int TILT_SAFE_MAX = 155;

Servo servoPan;
Servo servoTilt;

const byte MAX_CHARS = 32;
char receivedChars[MAX_CHARS];
boolean newData = false;

bool desiredLaserOn = false;     // Hedef kadrajdaysa true, değilse false
bool isFiring = false;           // 3x vuruş aktif mi?
int blinkStep = 0;               // 0..6 arası (3 net vuruş)
unsigned long lastBlinkTime = 0;
unsigned long lastPacketTime = 0;
const unsigned long BLINK_INTERVAL = 220; // Gözle net görülen vuruş süresi (ms)

void setup() {
  Serial.begin(115200);

  servoPan.attach(PAN_PIN);
  servoPan.write(90);

  if (ENABLE_TILT) {
    servoTilt.attach(TILT_PIN);
    servoTilt.write(90);
  }

  pinMode(LASER_PIN, OUTPUT);
  // Başlangıçta hedef yok -> LAZER KESİNLİKLE KAPALI
  digitalWrite(LASER_PIN, LOW);

  delay(200);
  Serial.println("READY_V4");
}

void loop() {
  readSerialPacket();

  if (newData) {
    processCommand();
    newData = false;
  }

  updateLaserFire();

  // Güvenlik: Python kapanırsa (3 sn veri gelmezse) lazeri otomatik kapat
  if (!isFiring && lastPacketTime > 0 && (millis() - lastPacketTime > 3000)) {
    desiredLaserOn = false;
    digitalWrite(LASER_PIN, LOW);
  }
}

void readSerialPacket() {
  static boolean recvInProgress = false;
  static byte ndx = 0;
  char rc;

  while (Serial.available() > 0 && newData == false) {
    rc = Serial.read();
    if (recvInProgress) {
      if (rc != '>') {
        receivedChars[ndx] = rc;
        ndx++;
        if (ndx >= MAX_CHARS) ndx = MAX_CHARS - 1;
      } else {
        receivedChars[ndx] = '\0';
        recvInProgress = false;
        ndx = 0;
        newData = true;
      }
    } else if (rc == '<') {
      recvInProgress = true;
    }
  }
}

void processCommand() {
  int panAngle = 90;
  int tiltAngle = 90;
  int laserMode = 0; // 0: KAPALI, 1: AÇIK (Takip), 2: 3x VURUŞ

  if (sscanf(receivedChars, "%d,%d,%d", &panAngle, &tiltAngle, &laserMode) == 3) {
    lastPacketTime = millis();

    panAngle = constrain(panAngle, PAN_SAFE_MIN, PAN_SAFE_MAX);
    servoPan.write(panAngle);

    if (ENABLE_TILT) {
      tiltAngle = constrain(tiltAngle, TILT_SAFE_MIN, TILT_SAFE_MAX);
      servoTilt.write(tiltAngle);
    }

    if (laserMode == 2) {
      if (!isFiring) {
        isFiring = true;
        blinkStep = 0;
        lastBlinkTime = millis() - BLINK_INTERVAL;
        Serial.println("ACK_FIRE");
      }
    } else {
      desiredLaserOn = (laserMode == 1);
      if (!isFiring) {
        digitalWrite(LASER_PIN, desiredLaserOn ? HIGH : LOW);
      }
    }
  }
}

void updateLaserFire() {
  if (!isFiring) return;

  unsigned long now = millis();
  if (now - lastBlinkTime >= BLINK_INTERVAL) {
    lastBlinkTime = now;

    // 0:SÖN -> 1:VURUŞ1 -> 2:SÖN -> 3:VURUŞ2 -> 4:SÖN -> 5:VURUŞ3 -> 6:SÖN -> 7:BİTİR
    if (blinkStep < 7) {
      digitalWrite(LASER_PIN, (blinkStep % 2 == 1) ? HIGH : LOW);
      blinkStep++;
    } else {
      isFiring = false;
      digitalWrite(LASER_PIN, desiredLaserOn ? HIGH : LOW);
      Serial.println("FIRE_DONE");
    }
  }
}