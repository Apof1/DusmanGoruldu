0<0# : ^
r"""
@echo off
rem ==== Windows kismi: cift tiklaninca once bu calisir (Python kodu asagida) ====
setlocal EnableExtensions
title Hedef Takip
cd /d "%~dp0"
set "PYCMD="
call :try "%~dp0.venv\Scripts\python.exe"
if not defined PYCMD call :try py -3
if not defined PYCMD call :try python
if not defined PYCMD call :try "%LOCALAPPDATA%\Programs\Python\Python312\python.exe"
if not defined PYCMD call :install
if not defined PYCMD goto :fail
%PYCMD% "%~f0" %*
exit /b %errorlevel%

:try
%* -c "import sys;sys.exit(sys.version_info<(3,9))" >nul 2>&1 && set PYCMD=%*
exit /b 0

:install
echo ================================================================
echo   HEDEF TAKIP - Python bulunamadi
echo   Python 3.12 python.org'dan indirilip kuruluyor (~27 MB).
echo   Yonetici izni gerekmez, sadece bu kullaniciya kurulur.
echo ================================================================
set "PYSETUP=%TEMP%\python-3.12.10-amd64.exe"
set "PYURL=https://www.python.org/ftp/python/3.12.10/python-3.12.10-amd64.exe"
echo.
echo ^> Indiriliyor...
where curl >nul 2>&1 && curl -L -# --fail -o "%PYSETUP%" "%PYURL%"
if not exist "%PYSETUP%" powershell -NoProfile -Command "Invoke-WebRequest -UseBasicParsing '%PYURL%' -OutFile '%PYSETUP%'"
if not exist "%PYSETUP%" (
  echo Indirme basarisiz. Internet baglantisini kontrol edin.
  exit /b 1
)
echo ^> Kuruluyor (kurulum penceresinde ilerleme gorunur, 1-2 dakika)...
"%PYSETUP%" /passive InstallAllUsers=0 PrependPath=1 Include_launcher=1 InstallLauncherAllUsers=0 Include_test=0 Shortcuts=0
del "%PYSETUP%" >nul 2>&1
call :try "%LOCALAPPDATA%\Programs\Python\Python312\python.exe"
if defined PYCMD echo ^> Python kuruldu.
exit /b 0

:fail
echo.
echo Python kurulamadi. python.org adresinden Python 3.12 kurun
echo (kurarken "Add python.exe to PATH" isaretli olsun) ve bu dosyayi tekrar acin.
pause
exit /b 1
"""
"""HEDEF TAKİP VE LAZERLE İŞARETLEME SİSTEMİ - bilgisayar tarafı (tek dosya).

Bu dosya hem Windows komut dosyası (.cmd) hem Python programıdır. Çift tıklayın:
  1. Python yoksa python.org'dan indirip kurar (yönetici izni gerekmez),
  2. gerekli kütüphaneleri (OpenCV, NumPy, pyserial, Pillow) bu klasördeki .venv içine kurar,
  3. arayüzü açar. Kurulum adımları ve indirme çubukları ekranda görünür.
Terminalden:  python hedef_takip.cmd [seçenekler]

Seçenekler:
    --port COM5      Arduino portunu elle ver (verilmezse otomatik aranır, bulunamazsa simülasyon)
    --sim            Arduino olmadan çalış (sadece görüntü işleme)
    --camera 1       başka kamera
    --video x.mp4    kamera yerine video
    --aruco-yaz x.png  yazdırılacak ArUco etiketini üret
"""
import argparse
import importlib.util
import json
import math
import os
import subprocess
import sys
import threading
import time
import base64
import collections
import tempfile
import webbrowser
import zlib
from dataclasses import dataclass, field
from enum import IntEnum

HERE = os.path.dirname(os.path.abspath(__file__))
VENV = os.path.join(HERE, ".venv")
VENV_PY = os.path.join(VENV, "Scripts", "python.exe") if os.name == "nt" else os.path.join(VENV, "bin", "python")
REQUIREMENTS = [  # (import adı, pip paketi, açıklama)
    ("numpy", "numpy", "NumPy - matematik (~13 MB)"),
    ("cv2", "opencv-contrib-python", "OpenCV - görüntü işleme (~60 MB)"),
    ("serial", "pyserial", "pyserial - Arduino haberleşmesi"),
    ("PIL", "pillow", "Pillow - Türkçe yazı"),
]


# =====================================================================
#  OTOMATİK KURULUM
# =====================================================================
def _missing_in(python):
    """Verilen Python yorumlayıcısında eksik olan paketleri döndürür."""
    code = "import importlib.util,sys;print(','.join(m for m in sys.argv[1:] if importlib.util.find_spec(m) is None))"
    out = subprocess.run([python, "-c", code, *[m for m, _, _ in REQUIREMENTS]], capture_output=True, text=True)
    names = [n for n in out.stdout.strip().split(",") if n] if out.returncode == 0 else [m for m, _, _ in REQUIREMENTS]
    return [r for r in REQUIREMENTS if r[0] in names]


def _bar(done, total, width=30):
    n = int(width * done / total)
    return "[" + "#" * n + "-" * (width - n) + f"] {done}/{total}"


def bootstrap():
    """Eksik kütüphaneleri kurar; gerekirse programı .venv içindeki Python ile yeniden başlatır."""
    if not [m for m, _, _ in REQUIREMENTS if importlib.util.find_spec(m) is None]:
        return  # her şey zaten var
    if os.path.exists(VENV_PY) and not os.path.samefile(sys.executable, VENV_PY):
        try:  # klasör başka bilgisayardan kopyalandıysa .venv çalışmaz: silip yeniden kur
            ok = subprocess.run([VENV_PY, "-c", "pass"], capture_output=True, timeout=30).returncode == 0
        except Exception:
            ok = False
        if not ok:
            import shutil
            print("Eski/bozuk .venv bulundu, yeniden kuruluyor...")
            shutil.rmtree(VENV, ignore_errors=True)
    in_venv = os.path.exists(VENV_PY) and os.path.samefile(sys.executable, VENV_PY)
    if not in_venv and os.path.exists(VENV_PY) and not _missing_in(VENV_PY):
        # kurulum daha önce yapılmış: doğrudan .venv içindeki Python ile çalıştır
        raise SystemExit(subprocess.call([VENV_PY, os.path.abspath(__file__), *sys.argv[1:]]))

    os.system("")  # Windows konsolunda renk kodlarını aç
    print("=" * 64)
    print("  HEDEF TAKIP - ilk kurulum")
    print("  Gerekli kutuphaneler kuruluyor. Internet baglantisi gerekli.")
    print("=" * 64)

    if not in_venv and not os.path.exists(VENV_PY):
        print("\n> Sanal ortam olusturuluyor (.venv) ...", flush=True)
        t = time.time()
        subprocess.run([sys.executable, "-m", "venv", VENV], check=True)
        print(f"  tamam ({time.time() - t:.0f} sn)")

    py = sys.executable if in_venv else VENV_PY
    todo = _missing_in(py)
    total = len(REQUIREMENTS)
    done = total - len(todo)
    print(f"\n  Genel ilerleme: {_bar(done, total)}")
    for mod, pkg, desc in todo:
        print(f"\n> Kuruluyor: {desc}", flush=True)
        t = time.time()
        # pip kendi canlı ilerleme çubuğunu (MB, hız, kalan süre) bu konsola basar
        rc = subprocess.run([py, "-m", "pip", "install", "--disable-pip-version-check",
                             "--progress-bar", "on", pkg]).returncode
        if rc != 0:
            raise SystemExit(f"\n'{pkg}' kurulamadi. Internet baglantisini kontrol edip tekrar deneyin.")
        done += 1
        print(f"  tamam ({time.time() - t:.0f} sn)")
        print(f"\n  Genel ilerleme: {_bar(done, total)}", flush=True)

    print("\nKurulum bitti, arayuz aciliyor...\n", flush=True)
    if not in_venv:  # bu Python'da paketler yok: programı .venv'deki Python ile yeniden çalıştır
        raise SystemExit(subprocess.call([VENV_PY, os.path.abspath(__file__), *sys.argv[1:]]))


# =====================================================================
#  GÖMÜLÜ DOSYALAR (otomatik üretilir; elle değiştirmeyin)
#  FIRMWARE_INO: Arduino kodu (okunabilir). _BLOBS: derlenmiş kod (.hex) ve bağlantı şeması (.svg),
#  sıkıştırılmış. Dışarı yazmak için: python hedef_takip.cmd --cikar klasor
# =====================================================================
def embedded(name):
    return zlib.decompress(base64.b85decode("".join(_BLOBS[name]))).decode("utf-8")


FIRMWARE_INO = r'''/*
  HEDEF TAKIP VE LAZER ISARETLEME SISTEMI  -  Arduino Uno firmware

  Goruntu isleme bilgisayarda kosar. Bilgisayar her karede tek satirlik bir
  paket yollar, bu kart da servolari, lazeri, LED'leri, buzzer'i ve LCD'yi surer.

  PC -> Arduino paketi (ASCII, 115200 baud):
      $<pan10>,<tilt10>,<durum>,<bayrak>,<x>,<y>,<mesafe>*<XOR>\n
      pan10/tilt10 : servo acisi x10 (900 = 90.0 derece)
      durum        : 0 ARAMA, 1 TAKIP, 2 KILIT, 3 SERVIS (manuel/kalibrasyon)
      bayrak       : bit0 = lazer acik, bit1 = buzzer sessiz, bit2 = ATES (3x vurus)
      x, y         : hedefin goruntudeki piksel koordinati
      mesafe       : cm, bilinmiyorsa -1
      XOR          : '$' ile '*' arasindaki karakterlerin XOR'u, 2 hane hex

  Arduino -> PC:
      R,HEDEFTAKIP,1     acilista (kart hazir)
      D,<cm>             HC-SR04 olcumu (USE_HCSR04 = 1 ise, 10 Hz)

  Baglanti (Uno):
      D2  Lazer modulu S                D6  Kirmizi LED (220R ile)
      D3  HC-SR04 ECHO (opsiyonel)      D7  Buzzer +
      D4  HC-SR04 TRIG (opsiyonel)      D8  Pan servo sinyal  (X ekseni)
      D5  Yesil LED  (220R ile)         D9  Tilt servo sinyal (Y ekseni)
                                        A4/A5 LCD SDA/SCL
  (Pan D8 / Tilt D9 / Lazer D2: hava_savunma.ino ile ayni kablolama.)
  Servolari Arduino'nun 5V pininden BESLEMEYIN: harici 5V (en az 2A) kullanin,
  harici kaynagin GND'sini Arduino GND ile birlestirin.
*/
#include <Arduino.h>
#include <Servo.h>
#include <Wire.h>
#include <LiquidCrystal_I2C.h>

// ============================ AYARLAR ============================
#define SERIAL_BAUD    115200
#define LCD_I2C_ADDR   0x27   // ekranda yazi cikmazsa 0x3F deneyin
#define USE_HCSR04     1      // HC-SR04 takili degilse 0 yapin (takili degilken de calisir, mesafe kameradan gelir)
#define BUZZER_ACTIVE  0      // 0: tone() ile sur (pasif ve aktif buzzer'da calisir), 1: sadece ac/kapa

const uint8_t PIN_TRIG = 4;
const uint8_t PIN_ECHO = 3;   // INT1 - kesme pini olmali (2 ya da 3; 2'yi lazer kullaniyor)
const uint8_t PIN_LED_GREEN = 5;
const uint8_t PIN_LED_RED = 6;
const uint8_t PIN_LASER = 2;
const uint8_t PIN_BUZZER = 7;
const uint8_t PIN_SERVO_PAN = 8;
const uint8_t PIN_SERVO_TILT = 9;

// Mekanik guvenlik sinirlari (derece x10). PC ne yollarsa yollasin bunlarin disina cikilmaz.
const int PAN_MIN10 = 100, PAN_MAX10 = 1700;
const int TILT_MIN10 = 300, TILT_MAX10 = 1500;
const int PAN_HOME10 = 900, TILT_HOME10 = 900;

// 0-180 dereceye karsilik gelen darbe genisligi (us). SG90/MG90S icin Servo kutuphanesi varsayilani.
const int SERVO_US_MIN = 544, SERVO_US_MAX = 2400;

const unsigned long LINK_TIMEOUT_MS = 1000;  // bu kadar sure paket gelmezse guvenli duruma gec
const unsigned long LCD_REFRESH_MS = 200;
// =================================================================

enum State : uint8_t { ST_SEARCH = 0, ST_TRACK = 1, ST_LOCK = 2, ST_SERVICE = 3 };
const uint8_t FLAG_LASER = 0x01;
const uint8_t FLAG_MUTE = 0x02;
const uint8_t FLAG_FIRE = 0x04;  // 0->1 gecisinde lazer 3 kez vurur (hava_savunma.ino'daki gibi)

// 3x vurus: 0 son, 1 VURUS, 2 son, 3 VURUS, 4 son, 5 VURUS, 6 son -> bitti
const unsigned long FIRE_STEP_MS = 220;
bool firing = false;
unsigned long fireStartMs = 0;
uint8_t prevFlags = 0;

Servo servoPan, servoTilt;
LiquidCrystal_I2C lcd(LCD_I2C_ADDR, 16, 2);

uint8_t state = ST_SEARCH;
uint8_t flags = 0;
int pan10 = PAN_HOME10, tilt10 = TILT_HOME10;
int targetX = 0, targetY = 0, distCm = -1;
bool linkOk = false;
unsigned long lastPacketMs = 0;

// ---------------------------- Servo ----------------------------
int angle10ToUs(int a10) {
  return SERVO_US_MIN + (int)(((long)a10 * (SERVO_US_MAX - SERVO_US_MIN)) / 1800L);
}

// Olu bolge: darbe genisligi SERVO_DEADBAND_US'den az degisirse servoya yazilmaz.
// Ucuz servolar (SG90) 1-3 us'luk degisikliklerde ileri geri oynar (titreme).
const int SERVO_DEADBAND_US = 4;
int lastPanUs = -1, lastTiltUs = -1;

void writeServos() {
  int p = angle10ToUs(pan10), t = angle10ToUs(tilt10);
  if (lastPanUs < 0 || abs(p - lastPanUs) >= SERVO_DEADBAND_US) {
    servoPan.writeMicroseconds(p);
    lastPanUs = p;
  }
  if (lastTiltUs < 0 || abs(t - lastTiltUs) >= SERVO_DEADBAND_US) {
    servoTilt.writeMicroseconds(t);
    lastTiltUs = t;
  }
}

// ----------------------------- LCD -----------------------------
// I2C LCD'ye yazmak yavastir (karakter basi ~1.5 ms). Ekrani bastan yazmak seri
// tamponu tasirir; bu yuzden sadece degisen hucreler, her turda birkac tane yazilir.
char lcdWant[2][16];
char lcdShown[2][16];

void lcdSet(uint8_t row, const char *txt) {
  uint8_t i = 0;
  for (; i < 16 && txt[i]; i++) lcdWant[row][i] = txt[i];
  for (; i < 16; i++) lcdWant[row][i] = ' ';
}

void lcdFlush(uint8_t maxCells) {
  static int8_t curRow = -1, curCol = -1;
  for (uint8_t r = 0; r < 2; r++) {
    for (uint8_t c = 0; c < 16; c++) {
      if (lcdWant[r][c] == lcdShown[r][c]) continue;
      if (r != curRow || c != curCol) lcd.setCursor(c, r);
      lcd.write(lcdWant[r][c]);
      lcdShown[r][c] = lcdWant[r][c];
      curRow = r;
      curCol = c + 1;
      if (--maxCells == 0) return;
    }
  }
}

void updateLcdText() {
  char line[17];
  if (!linkOk) {
    lcdSet(0, "BAGLANTI YOK");
    lcdSet(1, "PC BEKLENIYOR");
    return;
  }
  switch (state) {
    case ST_SEARCH:
      lcdSet(0, "HEDEF YOK");
      lcdSet(1, "TARANIYOR...");
      break;
    case ST_SERVICE:
      lcdSet(0, "SERVIS MODU");
      snprintf(line, sizeof(line), "P:%3d T:%3d", pan10 / 10, tilt10 / 10);
      lcdSet(1, line);
      break;
    default: {
      snprintf(line, sizeof(line), "X:%d Y:%d", targetX, targetY);
      lcdSet(0, line);
      const char *st = firing ? "ATES!" : (state == ST_LOCK) ? "KILITLENDI" : "TAKIP";
      if (distCm >= 0) snprintf(line, sizeof(line), "%3dcm %s", min(distCm, 999), st);
      else snprintf(line, sizeof(line), "---cm %s", st);
      lcdSet(1, line);
    }
  }
}

// ----------------------- LED / buzzer / lazer -----------------------
void setBuzzer(bool on, unsigned int freq) {
  static bool isOn = false;
  static unsigned int curFreq = 0;
  if (on == isOn && (!on || freq == curFreq)) return;
  isOn = on;
  curFreq = freq;
#if BUZZER_ACTIVE
  digitalWrite(PIN_BUZZER, on ? HIGH : LOW);
#else
  if (on) tone(PIN_BUZZER, freq);
  else noTone(PIN_BUZZER);
#endif
}

void updateIndicators(unsigned long now) {
  bool green = false, red = false;
  unsigned int beepPeriod = 0, beepOn = 0, beepFreq = 0;

  if (!linkOk) {
    green = (now % 1000) < 100;  // kisa yesil cakma: PC bekleniyor
  } else {
    switch (state) {
      case ST_SEARCH:  // hedef yok: sabit yesil
        green = true;
        break;
      case ST_TRACK: {  // hedef goruldu: kirmizi yanip soner, seyrek bip
        red = (now % 300) < 150;
        beepPeriod = 500; beepOn = 60; beepFreq = 1800;
        break;
      }
      case ST_LOCK:  // kilitlendi: kirmizi sabit, hizli ve tiz bip
        red = true;
        beepPeriod = 200; beepOn = 90; beepFreq = 2600;
        break;
      case ST_SERVICE:  // manuel / kalibrasyon: yesil yanip soner
        green = (now % 500) < 250;
        break;
    }
  }
  digitalWrite(PIN_LED_GREEN, green);
  digitalWrite(PIN_LED_RED, red);

  // Lazer kilidi: baglanti yoksa ya da hedef yoksa PC ne derse desin lazer kapali.
  bool laser = linkOk && (flags & FLAG_LASER) && state != ST_SEARCH;
  bool beep = linkOk && beepPeriod && !(flags & FLAG_MUTE) && (now % beepPeriod) < beepOn;

  if (firing) {  // 3x vurus: lazer ve buzzer ayni anda 3 kez
    unsigned long step = (now - fireStartMs) / FIRE_STEP_MS;
    if (step >= 7 || !linkOk || state == ST_SEARCH) {
      firing = false;
    } else {
      bool pulse = (step % 2) == 1;
      laser = pulse;
      beep = pulse && !(flags & FLAG_MUTE);
      beepFreq = 3200;
    }
  }
  digitalWrite(PIN_LASER, laser);
  setBuzzer(beep, beepFreq);
}

// --------------------------- Seri protokol ---------------------------
bool handleFrame(char *s) {
  char *star = strchr(s, '*');
  if (!star) return false;
  uint8_t sum = 0;
  for (char *p = s; p < star; p++) sum ^= (uint8_t)*p;
  if ((uint8_t)strtoul(star + 1, NULL, 16) != sum) return false;
  *star = 0;

  long v[7];
  uint8_t n = 0;
  char *p = s;
  while (n < 7) {
    char *end;
    v[n] = strtol(p, &end, 10);
    if (end == p) return false;
    n++;
    p = end;
    if (*p != ',') break;
    p++;
  }
  if (n != 7 || *p != 0) return false;
  if (v[2] < 0 || v[2] > 3) return false;

  pan10 = constrain(v[0], PAN_MIN10, PAN_MAX10);
  tilt10 = constrain(v[1], TILT_MIN10, TILT_MAX10);
  state = (uint8_t)v[2];
  flags = (uint8_t)v[3];
  if ((flags & FLAG_FIRE) && !(prevFlags & FLAG_FIRE) && !firing && state != ST_SEARCH) {
    firing = true;  // yalnizca bayragin yukselen kenarinda: ayni komut tekrar tekrar ates etmez
    fireStartMs = millis();
  }
  prevFlags = flags;
  targetX = constrain(v[4], 0, 9999);
  targetY = constrain(v[5], 0, 9999);
  distCm = constrain(v[6], -1, 9999);
  writeServos();
  return true;
}

void pollSerial() {
  static char buf[48];
  static uint8_t len = 0;
  static bool inFrame = false;
  while (Serial.available()) {
    char c = Serial.read();
    if (c == '$') {
      len = 0;
      inFrame = true;
    } else if (!inFrame) {
      continue;
    } else if (c == '\n' || c == '\r') {
      buf[len] = 0;
      inFrame = false;
      if (handleFrame(buf)) {
        lastPacketMs = millis();
        linkOk = true;
      }
    } else if (len < sizeof(buf) - 1) {
      buf[len++] = c;
    } else {
      inFrame = false;  // tasma: paketi at
    }
  }
}

// ------------------------ HC-SR04 (opsiyonel) ------------------------
#if USE_HCSR04
volatile unsigned long echoStart = 0;
volatile unsigned long echoWidth = 0;
volatile bool echoDone = false;

void echoIsr() {
  if (digitalRead(PIN_ECHO)) {
    echoStart = micros();
  } else {
    echoWidth = micros() - echoStart;
    echoDone = true;
  }
}

void updateSonar(unsigned long now) {
  static unsigned long lastPing = 0;
  static bool waiting = false;
  if (waiting && echoDone) {
    noInterrupts();
    unsigned long w = echoWidth;
    echoDone = false;
    interrupts();
    waiting = false;
    // 58 us ~ 1 cm (gidis-donus). 2-400 cm disi gecersiz.
    long cm = w / 58;
    Serial.print(F("D,"));
    Serial.println((cm >= 2 && cm <= 400) ? cm : -1);
  }
  if (now - lastPing >= 100) {
    if (waiting) Serial.println(F("D,-1"));  // yanki donmedi
    lastPing = now;
    echoDone = false;
    waiting = true;
    digitalWrite(PIN_TRIG, HIGH);
    delayMicroseconds(10);
    digitalWrite(PIN_TRIG, LOW);
  }
}
#endif

// ------------------------------ Kurulum ------------------------------
void selfTest() {
  // Kablolama kontrolu: her cikis sirayla bir kez calisir.
  const uint8_t leds[] = { PIN_LED_GREEN, PIN_LED_RED };
  for (uint8_t i = 0; i < 2; i++) {
    digitalWrite(leds[i], HIGH);
    delay(200);
    digitalWrite(leds[i], LOW);
  }
  digitalWrite(PIN_LASER, HIGH);
  setBuzzer(true, 2000);
  delay(150);
  setBuzzer(false, 0);
  digitalWrite(PIN_LASER, LOW);
}

void setup() {
  pinMode(PIN_LED_GREEN, OUTPUT);
  pinMode(PIN_LED_RED, OUTPUT);
  pinMode(PIN_LASER, OUTPUT);
  pinMode(PIN_BUZZER, OUTPUT);
  digitalWrite(PIN_LASER, LOW);

  Serial.begin(SERIAL_BAUD);

  servoPan.attach(PIN_SERVO_PAN);
  servoTilt.attach(PIN_SERVO_TILT);
  writeServos();

  lcd.begin();
  lcd.backlight();
  lcdSet(0, "HEDEF TAKIP v1.0");
  lcdSet(1, "SISTEM ACILIYOR");
  lcdFlush(32);

#if USE_HCSR04
  pinMode(PIN_TRIG, OUTPUT);
  pinMode(PIN_ECHO, INPUT);
  attachInterrupt(digitalPinToInterrupt(PIN_ECHO), echoIsr, CHANGE);
#endif

  selfTest();
  Serial.println(F("R,HEDEFTAKIP,1"));
}

void loop() {
  unsigned long now = millis();
  pollSerial();

  if (linkOk && now - lastPacketMs > LINK_TIMEOUT_MS) {
    // PC sustu: lazeri kapat, basi merkeze al, "baglanti yok" goster.
    linkOk = false;
    state = ST_SEARCH;
    flags = 0;
    pan10 = PAN_HOME10;
    tilt10 = TILT_HOME10;
    writeServos();
  }

  updateIndicators(now);

  static unsigned long lastLcd = 0;
  if (now - lastLcd >= LCD_REFRESH_MS) {
    lastLcd = now;
    updateLcdText();
  }
  lcdFlush(4);

#if USE_HCSR04
  updateSonar(now);
#endif
}
'''

_BLOBS = {
  "hex": (
    "c-oD9S(fW6u<ZX^>&->9g8Qci=0Btx5oFr3t7@Nn_VTgIMkq;=Yy<Q^VYC0Pp6gie$G&yGw{5-mx@{@_|Nr+tY#gjHzx?g}8"
    "e6}1YaIWh@e#IjL~ES>qcPt{v&PvPr~0Om?`7K#zQ<!buG<=y|3lB0_gt-Ui>oI!vi~Azj3lF2<DFl2{;$M%<(5m%cvZZGeC"
    "A%Zc-_?+Hx3dXa*kKL{nMj&4C;28)hW8iK;8{7kceL5DGuZ|t+CqV$G`aam)5_ySz}(TuL6F|TeG+A`S-l6vB-P;VE;8u?h>"
    "9fTsH1S#=d?1SMKc!A?7g8(GP1ZVVh&#ZEW{A=XIYmgn_Y)?Zo@Y<L<*6Prl~Ba6nK2Z|)wCBaJg```zarGcK}85mm=A27B4"
    "UwFNfrDV=fKN0@uS9cH)28sr%DCPDeyV(9xE=wv{MdMMYOYOqNO9RH15UbrP2%n1fTMn(%e-!=Zz8dIKIO5oeXtj*l;P49DS"
    "kfH<cTkEBG&%Ctl>xb47I>UQT-~=w*dT8p}8dILz-0v-2oBxQvcYIE2h@LkeAjP-kv#3EnZ~kb1-}AgCJ1DjW!*257y`9z@8"
    "`<}FH`&l_XTN5cJzaR+c*PcH5`VWaj*^<mM(CQsJX`KTKaP_5_w9ejQg3J7VT~{RcwI4(E1|~OLeRu?N~`xwy2ceT7Z4iUd4"
    "iyEmC6o|0=m&jG(ifN2667QVb-o5_}|tph;A?Ui0QsChG32F)p%lH0Rs#mG>{u;c+PfB4!Sw(D9_|T=jgBZ03&YSFu2aoE~1"
    "iWG$J<|1meawys$NJ4h-RMmo?U+8@24u0qG7l$P3?X-dO7p4XRjmZQTajFxU|zM7x*M1SzuXhEX?;x-~XP1LD^ogFa1}$K<l"
    "`U>`0x@t(+~S+D74f~sswerrk?6i(-R-qOMM0^xNsilh!-R;a0ZmZSA^D_Dy&&A^osdiCk1`rVEY?h`NEVV*~vM~|~Z^1#ad"
    "ytt^XG3EKXDLWh1eYhb&H|Fuqacs5XyFJWgnm=k8VYPAs@_}iFu2=)^vEy~%^=eFcKJf)u6v3)E@S1q#6YKL@`r|gKlMatui"
    "}-Q3ANBVIZ3EGR3hcKjb18QWy4RM*o}_m*!AF}AO~^<L$FS8c^Fg76C2dfKt+g?(20NLcRWYF>1Wc1PraVK(Uf=>GWTW}bxC"
    "nY~LbxD*coiqZ<QY1;bD$eW53)KIL|+O9uV~6VPS-kkahhR8L+em@n2iy~&b8@!Lvl1gK%cx}Pi#EUHg_pXT!7EsSSA^(qf$"
    "T9zmSISk<Q9INE~L%2AC+%6}0qwSI_)B^J+v<;P=^NBPChcp7aCw+D+fFF}Q+R0aHvrC(1KCq}9ksIMKs^=A&Ft6kaqJnYK^"
    "4z`9OPMd_20D9;r#u|qZ*UNE3D6sRx?5)9EX0`!wLmVTa8SYf9jDqvZKyxwHtO|`%^X^mwHpm@<9!;AM-NjBse<nEaAtKe^&"
    "?$p<GzxCXt8d@^pVo;stV+p@xf>Tay1YLjU+-`V6vH-pY#nYDKlzxlh#Dt$E2bkf>UMoA;o#y3l^xb=fdc0d~cZY?g7##fUG"
    "*g}rXxnqfNp(<eEE;g2t5KO4W2&YY6Xh8{h>W$WF*LlMcM4{J66M)%i)qv60o^>QLkhl^u3nAv_EL;LdyKdc{Du{<#>=<E)l"
    "hIW3E~K*1(r4S9yRdI1Sv~D@1t~551m2JPAUL1h{cHCA-1L%v-}Nc_+_uhx(gacYEWD(>tOPn<!{hLnAhSoADF=d13f{r&tR"
    "5*#>kIUj+15#JZ^b$fx4Nr52u;(%z>c6JSsH#4kBP84&35|Qs4w_#^=1tN5Y`DN(+@>NpAH_X9=qU`k)n4GFkpcYMrv&Ks}u"
    "iyeHD`%k0Hx%JcV{8??A&UxOH&7^s=HOnGkCx@|b1vRZ?x1FgJE!K_20yYT0wpUnmiG{gr8ar(H($+(^a+?Hi+VNH%Nx8gHM"
    "dH!B|nwSc040`Ff?k3N9Xn+OIPM$Di2@duS&J2#D4bCja;bcfZ&$DhjoEB)!?*YzoVGXUuD_U|F7!o%@<-qO1J}AVfMKFwYM"
    "Xo&Lf{qB+iE{?@&H+O{PjJVkyGWjS%dJMbPu~+nz1D4jB`Km9@UXGO8{Hk=KFmt*rpA=14ovDw{#q#z!${!|biN^?klE=0LM"
    "b-DZ+%BzJ1NO&u5vFSI1PM-t9D{J9rREzFlXcCjU~@q9c7w#j=@%ZzONVmH(ORk^1Q<XUl&Z$=o2z-@CPKiLscZtHX#E}x6}"
    "SI#jsi);uXp>{E7%?2`*XO6Sy2him;|-T+|yd879w#@(j}urLv@%AV$z8Rk6xamebZ?xfE@}nzDCjI4qWsG5zI+ZwkwGQv3U"
    ")+@?3U{G}&q*rDiBvkod0jmO<(DE5XqzUhgXjt=Xc)|MnDljkD+%$1A_V8$XF9CQxl9}S6avbcK%^!&gd)B2HrkB+cY1BRA2"
    "nyUhJI4oSOnvB~%w~-YQH7;mtEO{>W!?m>N+rTfEqM6FAlxI4%E<_joj7Ay9`>`pKyS-=1Gka{uetPe9dk;=-ka44y&3=3gP"
    "T^^#&xecA`|Sf%&cg=sEkt8eWDz%Ko#dHcp42R`g&VaEgL8}%Q%(-K=C936+qW(3)~iBQr&;kJdPPJ6FCUH3J1j;X-6A>O!T"
    "jf{co4UX8|?z9q;ba>*z1MhQG7RzRL=*^uUmt~9e%7$P<%DMmfQ2En<j7FoRdm<zUZbMOa(AB1^oz_paeF$Yjp2D(p<^3yp6"
    "knLsuyGy)g(}?%KZGwcFhIy5d1h#M52dm%E1b1f7Q<$7ExrS2)d3ZSeKOZ*H5jZkH%Le7L8G26Ey)_hHk$E59+$z4n%#1Dy2"
    "CHwEh8lr>HYYEr~pZ*)qM1-=PEKinP#!r6P4ex__JQeIN0i8?4;Ff+!Dy(r@|Xjc-ay+b%U*C3{yi-8xoC$rZz-HEihWd*}0"
    "SG%kj6i+rKv+obqQT6`jrJttj_O{INOBNKA=N35FNX5f!k#nQlvKsf&Mxv4LBrCO2TRgL=++F@g9@DKA>|VN!zc=(Wf~?JxA"
    "-nty26`SeS`bOrQ7O`myG`@&l;;X9L&YuSSQl4ZQF2{wE*rP84q_@=ue9{V6%n$++@I{kR?1F!Mksg8xJ(41OAPB$B!ob6t!"
    "}fh`&5t)@w}+v<4MkVBkE}`V_zu>QyB5?m-R-u`WozI!ry|eZtE?b=lUB9L96{Dzim=lG;4Jo46E^eF0Y^+c%AWNIxZN^ExC"
    "nN3UT!qtjFk`*bFx1H>}5J6wkmNMr230xw|LRD9<1k4nEm9HFHw#knS6{ywNC|l4&l_vL}B`x!b`e{mje^f`MFCHjuLkBZ~#"
    "#ce2K9X(UjRn2QbGIQoScaJ1=e-6CO*{x23zTUJf-e6E<J!M*&Ajk_(_CV%6>)8E+W0dKo38R9&3HgbjRb!9I-5Np!U`x2gz"
    "nLGGghYH$F$u#L_tl)nIz1?Y^E25Y7>`>hJCvCJB%^s9L-c8r_ZTl&b-z;>g>yqb(NRov||74-7+)jD^O)Q@*+)PA!T29~(v"
    "3#<y7@rjc(lA^!4(0?Z)u}uqNPup*Optn!Y|IkEinsBOUPq$^z|ua+c+WqpeA4!LrvxW8(jSE{YVS3M9d=~TCj4FU3=bp3)i"
    "Zi6DZYDUN5S+)S3Tt)y<$%C;gceHrhSfO35GS!o}?UbTy47hVV=y&<626Y;XlM<fNAr}Gx-cso)dI@3@xEIxjf%dr^|DvJS&"
    "sk;97#GoP<2C<(r16X?Gu~-?H6Yx%lasSa*^zhSOO$6dk|m3rv2XPsAKo4e?}%>Z*Vl0oX-m5?hS0k~OYdj}fwBI40qZ8!9f"
    "be52{b>i`=eo3r3<SY9G0nbAB{ts!j)24;Da1N+S|><)0boQ#9=9I=d&k_w3vQ+5!p%)~Tn;AAALJGp6VmWHEx)q5rbtg-y("
    "&=0OddRGmhP_vBSAn!5V#a7Bu{twgblXBE|44YSA(870tU^k6)?7w9p`nVK!AdVenoSp_hnz=np-;V%G%iz~4AcMgexZ-j5;"
    "qf3>!H?=kD_yk~Z_Fw5%7Iq%9n)@UA=#IWBwAz1^UmBkqTsfyEc69cSxU!JnC^=n*HVlhA@oyqu_Mom9?Ea<%eGV(d!_1PuX"
    "PJ2oYk|K+j9&}^`>+o>4SrmMABep6YmoS*lC`Y%gs!Cn!A(3hIj~i+0yr3hgD6>bGF|O;H3&qe+4zCD$_8z%1B}PGJ3nha))"
    "s{(eGuQlk%Jj<8FjXP_+yUL~Av6mbd0-_E-TgdttBC{54!M_RVtW$#mW6^+5&YSTAhcLC*C|71^Ym<v&vQ%*eZ|c2<)*NgC8"
    "Evpv#A`|?exfPA`7%5&yag?Jr!Q8aImH1T=xZw%u!U3WI~>mcH~sO*%q0VO|f)+e~+4l@%c<r&KbI$|ZBc4#8-O1c^|sT_c("
    "I#2l<=z#?y>I^g}Xi%isp!Ex!rEZFm4x*yt9iekO#;)5I+$q2B<ONVUU5HHsT=Y;8^6za7k1G5kFZrFft-;@D6)XDN0G*WQc"
    "wFIH?%D>g3(@fB7^VsTNqOdgjy}TyU0(BuJEp?(x+KNbmr~}>!F-bf2L+M5H5M%6i)~oFSh%<gIJAR9(`4g{7PbAxGQZ1hnx"
    "DpOd)>1BoE#|}r<wA+!_YV8?+c`C@A<~-!mC;B&6m|x9<uRcaJ$khVYiiX)ora>`U-NatYUM8<tBIL5luf|st=m~e6p4g6${"
    "5>P6z^f=Eb+OPV&q`ixsrAVr(tagXbMQ;Jt+30ACBM9Cin~0$gIHt|c~Xy02qpFJJ4evZ|iXE0pt6tsd&JIL)h`a^9`r2P`P"
    "O->@Uc%9=nO5I|ufdMSwbDvHB8U?!pCEdS+@jO(_-9E%F@L?bh=8BwyV>*m(h8cRQi<>~6Z)t6cJ?;II&t$f|P!8g4m(ZL>C"
    "RsW(_B$^=I3rYfdVMAhHw4O%m>7>}C+|l6;<_&nNNDYm=)A)QR6Qtj0b@DDJBRjmoXr(b4a~aRUv^;3{1pEEUZy2v9177g?s"
    "ioYs-PN3ve<{bq1nJ(F-stQ%hETZvsJ`H->|BEoyv-Nv%_;q%<G$`v&HK8SJb&xs;me9i2RNM8_}HFu@m_~b<zKvaIvv*dR2"
    "~UmGP7!F!+Qn02_h)J<269abG#K#DK0qqzWDs|^G<K<`3?SX9@pSq&h&W~&-UEI^GIRca>jKRc-^|oq?tD1zo!jwe+bhqEp-"
    "hpWSV79u&+YRS1I+|EPEw=IKGYssQ;oIJCtKKk8vzK(%k=2j?CyzQ(uGf%#0q5&bY79e>0%ob5;Testp3;X5rfsxI;C{KkT6"
    "2!D~RHE;I46*Jqv;L)@g!OjcY(hxiNq7I)~oFWE?&O_cX+_&Uv6ifh);YRSe}6Xl`w=q?+B^%BYk)*bxBi?I%ZomR{A>e5g="
    "c<1R6&}0M@pf@Jp5v#xtc6h^B;Jg73H-*-S&!NeH1Tfl!+rogyvpwSyP9{$#BY$hi-(ED|E8`m0j4g1AXSCgky?j!}lDZ!mZ"
    "Dt~%eS$I(E*o<pI|BxnlNll~q#*u=^@@X~MNfmPmU!b!I(&5ezI6sx_iI_rg%K<xut3CH-|N;y2>9I`1vjG!5^w$8D`pH~bb"
    "+R_#;Omh2GNO348onT&IAifM-GuuC??M{D+L!$IQJ(j25Cpclvsjcm8ln%;Js(bbM8CS#L!!G(-K9Lq(Jy7+R1@Hvo1L0%D6"
    ";x-8UmAEOI<$F%=JzHje%ea=J~*RIqEby~r6VVZX_7n&m$i){t3iBde4E`Up*{3DP`PSo#Ct@kBfM>SiwB6)t@X6RQU-7!)6"
    "%>Vw2@%(F7BLS!dC51~8z5i?vNFJVtvdaRHPJ=d73pY;0}Yr|ebuoz`{6>kpp3~77#p>Uz|sBxZ@4Jgd)f<ze|2i&nd3+3x("
    "{dlk#2fo9%0Uf7R#DYO<7beDYUtsypSPL|&C}W2H)f{(c&AsmjRlpGtx5DnAF^kYOS!2qx=lBoE@<ECI;!KFvI0>uvg*GGr?"
    "_nzPZjBWWdN>CSaPKVZGFbs%zr&`pa@wtNc^1d7Mapv~S$2=!v+9F&rGpSVrFz9#5x%j~<lh}Wz+K=aG&uM9Y=GeGGIYppfY"
    "_kq4bxIT@&yl4Og6%1cqGwwgPbelF5AvZ*r@~q3|a8T%in;GX)AR_1rD;#XLYPNpU(%%LQrv<#9*+2LIfbpoYQ<gYML1fpx{"
    ";U+NZEYYo*-Q`2I&?!3SvpLNNUE=Q4`zbLCWTZ1@c=quQX4v0@JDWdcL+zjQzw8yU-kfOnKIkQ?tFoFj(3)_ox(%^EKhI~o;"
    "1SPAaH$EJXtsU=L+7~YujJQ)F#_jH&U)XY^q*oY=$dD{3a{Ih%+=s0NYN&s0lIP;cQV^g^y<VRzc;{y}atWiKO40!vK)jX3r"
    ";h*8JG4EW3EWR-r@QVoUX76B1Hjr2l{&~QLVvY;5ts`Sz9&S9R`}Cf7M`s~M?Dsnhs6^^cXS_Cp3IySwGaHu?T_00`YKiyjJ"
    "7=Be>sV_c3yboYkPEPFhdST+*|}kO{!oveYej6p(Alv*Z~!oCj=c=RKhu#q5Q1W0fx*g2lqWv(e>XlSZ>)ImV3Zl#Nd#H@sg"
    "Y{7#`hl@>1j5sb{vAq^AFFKNX#l=DYU358R4I^tFIAdUn!<-S3TvHBW{8eH^)N!qo(4*FZ?r0A>dhcm~e#NJ8OqaLF>wbfi+"
    "(EI^tL@<6wokm=}CUbpo3~;h$N2lPWM$ijh){lx!MF_~+fKG8widSG@KJD(JVsY!HcKd|vqH<<ntQSkxegic-0qpvL{h4a;w"
    "Ir8ecmfuzd{UQ5x$WP%iT$9>^TD#b`-6SXSSoOA~HGBcqN|KyM86>_%l+MD6E1A&|`7a|D%Tq04lXgsz=9)m?Q-q7KV+N9TN"
    "QYZZLYciOcwH&V9g@D;)(3ha-oi4oHGVw0o5c0HHW5**APwo(M-rDcB>fY9v@@%~%1EMFpF!923zFguU{4>}Sz@`9p1+Xo|w"
    "E(1wg=BD==dvjTJ(pMqv$>ecHyJmfT_&Q^i#}7oO-`mAG}a0KjHQDZ7GHkN94Ct)g5o{L<?}PQN(;*PjmB}oNG1!32w82x3j"
    "fRzKL@$XO9UGyMSz6@YrOFMKRMuo=6Eb^7=(ZR*Wik(Al6v;=YI^2<Ec)@zOp?*#zDaM&%tp#)%3IQ&;J@6$K!fK_~(BOj^n"
    "s(!KUMnW#xn8cq~8&N;3UxaI%NP8ej5}47jv15WzAKK^X{Ux10>+H>_?9^`($w3cBA}$BN{T<rstT&nqL<Fs8UKfE&T{@4F>"
    "i-NHYA-x_g84Xh#`c%ASQO(V&4_iGvUzi7AGaS;BQy}4eaD*H~moHi-h@EadFnCDb;b}iczgn$0mRC9KRlaZH*{+MbnyeR7Q"
    "o+;1F$BaXpoqk=ou0@4^{+5OB>5opvZYuXB3l9iuw836BDZ)QLNB-Mjr}x~Kg$@5&wC-#R|NPg$obKcUJQo?s6%G6%=D<U3n"
    "-G)y?sl40Pr0oDwSGi2%m7#wR3*^T<$PZIt;!^xoThjWyddmZdDqoAI~l{1sIcoQFvIFt8ZNnvxP=w|+1d49+$ft>c)4@rFR"
    "r-%Ed29-O}7h@@Xy~%pOr7=y;x?1M`mfmApCPa;E2NWYr^Brd<X@Ezm;Q~*%ItQ_~#D3p4@0?#l)#{rByw+wb5*f@Xz1N=v$"
    "bY(_EJU3jY$O>NHcHwT#-LuQdh-DVF7#3u)#yMfhh*NaOYz(s*Co`~o>o1jr_If>7NW3oqIc{8%r<OtE6qSa9W?;8-8tSn*("
    "6KlCat<ldQIhnqPF6oRK}f+YMi_q?f>>)HtH!QVUgO%#&T5_Fz57Jh>pLN+zv9<3M7j@}{*dmg6<|IAWklct@Sd(&_snZ0ST"
    "@ZHIvJfHjW>9i4QTR6ZyToQhMXE~Yh#y<-hPf1&8P8K`0D8OBJ<CUN?ux?7XNH}@LSiC++npOXU@Xz}aoI}W~3nb;wK{n%t@"
    "Xy?Iz%Pm07JhhNh6lHcG|k;;uE}%e_rfePS>(0)-B6R!Y0higa8$`%nK719K}xgF32W1&PWWg1a0*0tUsJkb81T_J)XZZP{&"
    "|;i9Bbo(!I&LPxVC>;<J}rN-LYRk(1*iW*A^Q5df~Ng=h<aBXu>L8^9%n>%rkxE;f)^j@^6Dhg@u1s%v#C|cHP%NUl*G2FZ}"
    "bPmk+t{4txf$rR&l+oh0pQlgq3%pFzs=-M()7btlhn2><-!w&rsPi3$<0f{`jWTcM<xJP0G2$Kk9LI@M@aOhZwObwMXT8db~"
    "p+YAc-?8}Mhbze%pN=TObNWwn{)d^OkosB5V#bg@2`?3=Lxy`Y6h6;TZJA{)yRuz(3%Ciu{Kc|1#6PgfDX9@rOFMC20VmQVi"
    "{PPQ1^sp;Q1>DY1G{0E4+nyS3ZH)Q)fuCyc-IPK2XZGT-Ykjt!*Upgb%I3HV|IFk~yYTtmc7)K`8x!b8M4I7|!v3lc=C$60k"
    "cFnECFoaX;vl=*BmDDzT)$qh*Xy}&A_)Kdr0+=*NT}nz2O$XmEc!;Asz5V)@r3~^PR6j5`3n%Xw)V`+)*(CU&gZ!{R{z<na!"
    "N*qU<J=!wUq-dkZ<LnRq%+utz$J7Cz5f(Z|`@s<0*ph&wt(C?`T^ugYeH75_eDX%9XFQVr{eftf!QPfBwGh_nmehASdewp3c"
    "}8%)D8iKM4Q)Uz2i~)CvFm-K)S$5B5cG+#YVvYj^vX`_s*@6aM+HD8k(zk2IUrQyx*ofE<thWMB75S^mbVLi@7fHe#+pcrF5"
    "`?k07@Kg0Lo_9GQ+bvnkjlq5VCr81&7zSj<;mDji}ufg2RJwnnB4T9UOG3B|)$v~r>J{mE;s}anvzV9v@l;_GrMDn9iU5#LV"
    "@lI6DYTQ>r%o^Dp7$n5-zSydzLA5g2x77#(jq!1ZYklvbwD8ZcZz<MCqhS}{hU>NIUijzD_!;ay+Iw2>Rxk>}Kf`lbkny^*Q"
    "*_Du+F2r&9>xvfpXagoJ6Y|RBl>nPn2H5Yw3Q<KGvZe1Wa{D<>X#)tUIcmeY){_}$Eb!28<@Y5sU86d|NLWFwQ=^7iDg(?tZ"
    "6F;hi>)m7YRGGy5IhFM<1Z+=LB}-zkspDC*^#qudmy$1nQOzLlqYOnP2X>T`&L)Z(rAdW7)EsW8t3>5zEtxoejo9h1{goP@b"
    "k_gnwq@U%i99tQ;6jAp4HA=-ik-KpMxJ7*Sh`81OyU$sQgqX>mWRG<E!}Z@Tv-{4;arJ2B-3-4a?W8(IsWcjLyf_77U4@(Jm"
    "3)Pk2A7XH~lO8h}K`w758CkB=dN45ceGzgyvt>FVKj;!_uPgqo5-`Q5Ra5%p1btFvq#8T0?-=^!1h37YX%<*pU!pt00q}I4S"
    "dhlL9E+SgVX?FYue~`E38$8P!M(06|@Xz|OJ}`D`tLW=*_mPBu{szF>*30d+b<~7k_~#!<5Q%16$q_0Vb54YRRwM0AQT>O(%"
    "eqiXX9Q0yEd2AfmJs~o)!S)}8Kq(@htoW*u^M%2bgX;~*cKG}85!s1G=Db~f^T)=f+YO&FFm&B-CQvW|NPO=cIac?wq20-;r"
    "O~B{Ii$M82Q(3jUMm@Hxt4?D?NZOq3L(&>C3kEoVK;cH2-P(`L*xI_rhXEcUL&J^Cc|&v%%aMyFzcg8qF0=B#$P9f1bAAI37"
    "}2sx~s?LMzG5Hqlnf*<6_))S`49@ZMue!ty6Z2YEW5U;3H7+KS=l3g2KiP=aSKPv4(n6-O3gSysr;N~CRISLnB?kPjDPPvZs"
    "XeP0ak!)4=IG3=`s7RR@9WT>L70zYh&CqvHL3i|Bf`yy|A`E-weG=?Y@hEbk>7XDe#nRP+@zMx8_t;WJXi&a~Vztv-zzVIx>"
    "W%~z-Z_R96ub&s#hJ_&fvl@k;jldP|wh0au5dPUmO}gDef!=keI()xX5dQhcZP_Tk@8kue%kgz=^l^uWiR<3D`eyJ)@0$KJ>"
    "K@kgPvi6D`(g9B?KO{G4IB$`atrM6owi}&pSk`JU5O+4OF=@oygqn&y?gCn!ip|yNwFM7npvK*jeFtpc#v6<hH%#x0RM&;ee"
    "iDG4E@4Cm$xp4TwlIIUUKczP2n&h|Gem74R#;k?FR+?)}wV|XNH7@f39CWK1>7}-?tBt^1SbF-V*dy<wv~l;-SaAy{9{{LG}"
    "H3e&P0(XW^fpx8<QxPO|`Mnn`OM*C~S#@NwrHM+uR8!>*mBciRZ(;3eUonW$%x_QreBAv&G-Vp;=Lf9*((aA!Lzt+kjN)c5z"
    "PHLP1XcuDwY?O07$cs3k_&t-%F{LN{u?lDgJ&_ukXF;-@cpQ%ypFr{Gl=PApi3yvgjuiXo!9Of0G5775p4LF@l1JNW0yF)#O"
    "vOivH6aE<rbavx)oS_h##DN`Q#)03wZYBIP_em4LHkb|wuvj_*kVihioFCV;E!*KXyl5bF%ct8`xf0f;gye!G{PW2vgG}*I6"
    "w)j(p<zW4D~8~#Tl-Up{}Def;_P@Af(R=j!<`4p*@6}R*&$qMutR2p;b3vAYv6enJvp{V_~$Zth(Ws%5!^mVrDn4>QDxg?Az"
    ";YbF?Xqmv0Y4wPr?0!Xqo$4F^-k51I0E#T}Y%)xe)oZQjS(^$6OdI9&80xra+psWu|Hm;U=t4JK@TkITrr8@g#wx!O3f|bv&"
    "mBI)?jf@FD`ky|1y(7sX%@*S3-lWsc^yd&7uTv3t*DZRbCFeFx~&b?cDCPAou3Cj7!bw;N;(kTF3<YlWQQsR9UabqB*g2jQQ"
    "2yG?_?D91NLdi41s#d8J1Ka;M8)lGH#B!!U1_6AD_;h%}c&5WVwwDMdle%@82n>;qd7wmBTJej(;3SL_q;1VZCo726q<T<ZH"
    "8@XWFC_at?q(1RwH7?s`{*5!Ca*5O@+v|wMApCRMR!|P+CIfmW1A3>&UXLLBvj)RalkVPNNm|F$cT9ahxhL7lkUX!_NPv!o;"
    "ryIx#D`eHtFe5Ojz&-ZCd(P5B35>f2ZeveRCi2u$5h|EZNAo>3hz|5-J@gSpTBSWeJ77$g?~=XZp(r8c4L4y26&%51PThlT?"
    "pZyiGrh#4K1*rd|f;P08R|afH<E{M)^OGF`bNcyp9R_x%3A;^yictkY13c?JsDNPq`<Zrp1E^&a<XGA8X3tm}tr~q9FG-ruo"
    "k?->_C#0Yt3#7~);7L1mMmavcIX?fi{OLs@tL!?hAPb-s7Md+}xApO5zs=ehC)+KZqgY<cRbHI}~tO|J-ISZZa`U_R`ON!`3"
    "HYCHQi-0+-mNVQ6CCjDZ1HKsfxa!}RWI1-E_!8j6<^I7;hW&(X<h+)lffso3uP@Zv(2E3#xOM_czed>7>O)!?)=B#z*ufA-S"
    "L8Ij5(S!vsoo6_ixJ8>mcJ$OjR6H*^@y2N#sX+)kR(DW2n`hvhqJIqT{58)!3jdt9WzHN4P7PY2(06Tm+8jt9g@5j561aUMh"
    "BpwFcCpb7I<4`_Z>;UD+!p`gHO6?;=d=CYaeJL7qXQ+Qyqe2u6-)U{&)3Cu&`H&iI#7>YF=19cI4F#X^2DrhUywPS&#6;`Au"
    "i07ckcY8c#4<S_*e&Dh*i#wp5G166O-rzR6LmI#;;=%5O?g<LgWqyu6l~ota?gbqPUs#nF<c3f`h^QqVUhAj|ngPRr-?mto$"
    "=Xk+^;0_vNX@H~q}f+To2+_~++7C06pZ$4903#YW552?46T@@-!QF4C`=d$`Hw6-42mwa4R(w>#MC(a?sO7kkfso=i5hA;Od"
    "&gET;F3=6;UUT<1rEnQE4qd6JbwnA+C#YyI23v{|8Z%;+WJDSHB!`eTHFY8(<6_yLpTl4Tv+YL<kRsL6a2b=#L-p#l~^)*20"
    "XWA4{FVHb}XVCA6N>>D)XT5vR+CPXdzn7A)9?G-1YEe~zDBw9<GGEnDyR1w2LJm&G@d8Uj4s5m5n)+*H6Fobv@j9b=YWZjz2"
    "@CeufZMQkktD>R#q@@f1xJd5D}sw)z*&t+7xGwL?nf?`42kRf=eBz3hzSok{~X+XJjY;-m4C*qo&);OOb1UZw#JGFAA@nt^k"
    "k)FP6SfkzWEw&(S7sKW%1d_kn|UxN<-BZn9qvZQ?~WDR<fFAT=-|&p>knmqSvHzrW&JL2-V~r?Y!J5{IeezE*UYHQK^^j-th"
    "=13jeIFJZa&NN;8j<7g~kdm5lJu@?gAlT_2yz`fTxF6#kiq9LvI5VVqTU$aQGG$--IZ=Wi&eIYQA&-`)#AX?!O`@!;2<CHHb"
    "6P?<Ap(Qy?1x!K|2FAao<Iw=j11QL32L+3x=_9IQvY5T*jwLk2-32L#%ry<G&zC$=al3a<Mjx(ZVl>v93lyyGR;zDaYQ|>2M"
    "s*|zsb&Ew$t~`qwhjU{*ww#b{3BFOCrbCQ{(YY~Q$@FosLE>)aI?iWfJIi97BfgSLYdc`~?SRKRM2^<Ls!LJ$XXS4Xh_2xwn"
    "r&g^g*q<YRIc#Py!yul@hvaG$w+T*d<f46XUrT6|19ANU&8a07t?j?{AUV}CCHdClZ?c*Y8t}=C&SMBA~IG#^4KorVJLa)%#"
    "&aM?<oAU9e_fR?y^u;<75Y{IvJ=YCf~Bp+k&?#Z9g@WohK88f6iUlIp$>AGlz5+Wh}$1vGj9%0C;&UZ+Lr-s&6_sD9;5x5wj"
    "0Ga{9E*dw1P-!@0KLe7=ku$voU-9&UPhxEQ1l@P3{P@r#E`i+elG%GZ5``<V0aoS5W|m%pL&Puq7kjr7t)TZkuBM`C5KNiXe"
    "nT9q0ONRwkn!AIerHPwDf4Q~BRrY^vTHID0?ljvLNEFJ#Q*fJ+^o&Wqe_gRR;&QpNb+0PuH+wO&bW`n#MY%)mK^-?^6&&06C"
    "#ZO58L)~)4L?2+a1<U2bpsU^^exJ;1M><F0pD7pQz(+20!1!z{g<*Sm<HA3~Vo#od%598v#4bA>kLR_7P`dZr&B8MK$L-oZ="
    "sedn;8SDu<$~F@%t_4dKU1a~+zbXRd0W~j8c7C=io!qdkz0|K`UyH-xF{7Dc!ZbEy>vcbp35bEo2kM+_i#f|A<Fg(-LG5cKe"
    "JTJvq6kbL4t(>9%0N-Q?$mbo}va2Q+m276+v#T?$%Oy@p<|Yi#%z*gUZ+mWwTywi=fS5aet$mzrixY$(6wK8Bb=an2fT<I)8"
    "&)h{lC=@W*yvh>Q<H|3I@jC&EAbpb$pC2Ib?RBWsY1DE#w)9oe}Ba9=b&$*R2ARDtl%XN_ZrNlma)SadTTDe%E72wsoG(;`f"
    "e%Bpu?a@sn0n|KZapWp(X-ynr6-@tfL_-CGhs;nf}U}e^wFw~YJVRY~*4elO=f3DkyEH`b}gCM|o&Yd6x6Qr^p+oD9m&b^$D"
    "Xn~yOxRN?v$cVx}!;s9h$H^QVPlVmERO#nAFk!Rl7XF#LCiTFC0>#XX01@EvO@H(m)On1m53e(|p>`PoVJyAWfOoiY*=1urK"
    "P69=E(Z@D00#(OqL<k%HRM6M@Xs8KWvH@qzz0n%>2#Whtkp<Q!DlL&M-ad_myEb`QcRxn5idSOfc5|RlntJ(;xj0PbPgUdJ2"
    "q`Z4J<a#kBM?Gx7zvq+=vSil7Dq!^_~!#(~YLpyQA>WZZxB%?%5*`369o*&tUcau(iUC+m%#ffPSaKt-2U_e--qj@Xv_t3i0"
    "re=hNj`i172$F-Dh@A^$mBFC%agGr2-6bmZ{^Ja*bvitx{^hKd2!qiq%bQr*$(GyZPgSo#?w2J!dv`6-q0p~Ww+p4UU6z`Ce"
    "pLasVgo&w)1mE#RL@%)DH&q3P<XO1uvbpE)VnX9~C<3cYEs)@oscPP1|=|}i@2*mEUi5TZQY7_o>roT-D={EFi6#n@y6OmP`"
    "AeGkmHn)c+f)6TrPB#rLErRD{gn$0aJh(+TUFxQt0{Su!+<Q>3?R7C7PosIA|NLblSf_YuQx6`6f0l_D%S31g_QOO79Bt}rU"
    ";f6YiO~M*Vd}TR+p*QX@XrTNAY2mzMX;Td(dK(07~(ey|NLAPzbyni?<)%b{9F}W2&sK8gxwqKc|eFgxgx$7!O5I2kHWQOCH"
    "ynbUjMNGV3vFV7$7$8Uhn1tV62_YcV2aRJ#%4NRXPg)+;CIw7W~ev4Lc#*Qx?KMKUalY)u$o#w4w0NZdJJj;=>-Y+<Ls8G!%"
    "t@_6dQy4YY}8<0)lto9ISU_~)mAy!N$V2OrL0wlF*EhPlMFg*=V&+ZGaA>-jq2pLrPdZ??qEM>aCVX3kQk_wukKPt##QAOYT"
    "9mXreJw(n`~JQ*VVGi@I&6>T36W_sEfto(S`3=038sD;v6LOODj!rxvFO11+Tgq7d+#0P0C7w6^GG)2iG&rXOHz<%k7f7ldX"
    "R>D8KO{v;SkUY&Yc_7q)?sKVI_-D#NA6=O$n|l1sLh~q4k_PsO3%_m8e94xvP;s262!WQX@#Ix&-0h(-dX!6B&!xF}GNtW95"
    "Uj*pwYJVjf<7}e^$|O(H!>9mn`_^QHCFyPt}nU$fju9A>9;tJBb?_MPTTDsg@4u=Ebt8R<HU~>{1y`Rz%n}%AE{xD*ZFn$qV"
    "OntJ}d~mCBm1Wn854G*xGv@f@C1nwkLiCp0&^!UoCN^*xo+fcD`ug3Br8j1y6dp=6dh|Ea1RWI1R+B%n(b8S*J2GaD+$}9!k"
    "Uo=h=B%-NHZXsUQd+GcUUAf=#CkzzYT$rbUH+#*`IS`uVT$Jc#v#h1W7O+*cI-`FqXz@vQfR7gGp&x5jxra`Ha&nwTTMXYe&"
    "iKESf}O7pn@@vlQs3|A0^fBvsSQ4G8kg@67&6a^053CTM>-QvEe@Xya&-PZZsPj2OFjW(`Kym@2JN*yile7?}taz9%>j+W2f"
    "U@RLr(i|2Qg?}CdIuj$p$EBSupm9KBrbbzbxm}A2|NPr=N8?`d!NuUAhw#rlp@tjqxMhi}W9RBHK9k?>ZwUX)mGYy3)@3+%R"
    "v3MN%Gbfir!2#=sGNiMlk&YEoll$EJ;&(y=k>fc$gYkZtR}J$(;edK7Ir;=v@h8W1*V$f%KZfpS4m#rIpNlL;Ww6~J+=N*^6"
    "d16DE#xuqpyh1wnu|4Nn2{5K&c-#K;fThQ(O%k7$jmIJx2_mPkcT-3$gIewz3OGPsfS_CcS(@ARh{7n}*_1OxHQYU8PTzaQQ"
    "fdt`po0s2SJ!&-4{>dzGJ>j=<gh;axlw%ATJRk0sA02V+&w8Jo<qtkqdzt!#A*|BQ*oeOqskCW!G(KN9LZg#-4fGaGD;wcm="
    "YQwe89nzS$-0cX1#4OwvE7ydbyGN><VZ})z*+n<f01mzKm9VZ)wf6kCM9<?U5b?`}yeA+`R87dblX}4{;QTS(pQw|+>H3QEC"
    "H(V0bVjX$BLTTZjIqEw?`<yRs?9L6Wu<Vr@;h$N+OZLDOPD0orCAF>11vCOKNIIXtUBL%MpMNql$XqM^x-@T(G*`Wd=X55J8"
    "k9&4uVMxvX@w6pvBqJQ-7|amaZy=VHLpCLOP<$bl%(m8un(PgwW>CW^%N5%;h*7}fIfM*TZ0oAbc%zv<uV2c2J?&S{O6?G@v"
    "yi{4<Dh=3?;>-QQ!f)CnNlGsyrV4(gC|2?m#qaE0h5u3opK$3y+jyU%Q$U&tI=lWod)eFxFKwn&<u->-hW;MsVTUc%l1s=Q@"
    "vZHuVMx;`6QaIn6fa`s~R);hz%>)v&w~PfT^1;c^Z(_WXwM&k5?C)w?#<Bw)Z7V^!S&%GgtI!av{K<8dV@BlvJ^u+PTq1NU}"
    "AmBi|e&41>j1MglCR48jc$$Kmk6+m}8b1$9?FRCvUN7baK91#sjl*=d~Ty8WM{<*Qv-!Lk~9WaFqkwkY~=^+oLg@2ZZYX$wB"
    "!_MuRPCGnXXoS^xJwci)@iIK!9I(thnSNn01^u(0g@3L*>&tq=WQ+*siqEh1=YraSW>NTO$U`Y*K^s`SrF;_>>@r?Wkc5Axz"
    "(dz&mL*^4z0L<iEYj@BEK&Gp)n32Y_2iI&YNGJZzp?AdArC!-e};1}c9BhY`AM@KR~UtVCe6^N8L<Tdf|ZCo`CvAlr^WNdoX"
    "?VHo^w}tu034;pfhK~bH%$8DEzay5p;}qp4ycNCzB6qo!nDTX|%?NWg%ME84xhPmt=)^sgOw?Kjtp6@XveT9?d5G_L_E<gRy"
    "oK_~{l__-C1k{&z6ubt~bYX}ev@ydcLT7nK&mcy8y$!iyqkJfJ);N*E7oL@dvO0@VOUV7peM@XwdP6j-P{f`Qu<xq$;KMs$y"
    "T82CS~r-)BhUeGHV!*}8Fj|2<edH^T6Ve-82&nraQ2>5`uxEbj|X~5fycSDTizNqlea5M%Ftz)ks2eCQNZpG}vC=sJ;@UtlV"
    "bL8W_Bdh<Ri4+K@36q|0b$QR(5er~Z)>D?btzkj2Gr?Ol)23wZbzZ?J{E@x+h2#(uXAO(lSGVxb7ejm|#whUIoYS%157roYS"
    "U(|&)_9#q{8KF1`+=|nDk~eJEDHa8a+@x7u@2pXFzsvKG=fDvFwM&i_rmipNuwiwvm{QBH^1e?t<^gJxul(VHD*qjcIJt(Fe"
    "s!p5FuB*XFGp`E*iIB!m)x}BM^m6sKZJ<t_toIJ1chG^LkeLPT!8Z_@x#odFDb0|9mq=z70J#jzMHKn)S45T;yS?@XvZ=BY_"
    "jOZnuCFxR4CtIn<5m7i&Ciiz^rD&F96>wMd`q(yJb0rF|Fco=eGBPr9+FO^}3tcHLa}_r$y&%7Zzu!$_m>&szF)!QxVk)c8A"
    "18&UW~xR{a={#nl};;N|oI+27Z>-tuZp7<U4vBQYMquwG<Ynh3=29*0SsT2O0_M>nQSzIz)sXg2KZoayOf40L=W;+L;L^XKp"
    "OwGzCtM8jXUL+1bkCAjf*PWBqxiD-}gnzEr8=TquI#ZeMd}Y{z^?o?bD@qTT=67Jgvn)FOe|s3No8z(e53U}x!TFa9cjxnZK"
    "J4n{`@CET2a6T{Xx%9M^U#x@<<Z{M8-dSgW0^$R;y4}6BK-4j&ny*Qo8_Is=hs?e<?AL<_Yj_&4-g7^>=S6oL!nU%ZZyaAI0"
    "YVOm+Qcdhj^!vn@!)_w%lm77yX!qa$pFxdn<Z=kv(79Q=P&;!*NRV5c#m6<A^(RZH1{Ao{&v-;5|nZequH%;(`icf2J=EZkV"
    "$H&UHRNcZ1y9$rA-(znI8{>Ok;>@f~~$ku}bC0wEtcy7O?FBk1%ueRr&f!@Hpu{@E)XhmI_~&Hcf;q%+UcSG{M|2L*#;37*@"
    "|%Z(T?-Gd8jg?_GN7XG<{oSmXnZa5t2WMQ00Vm^hPYtg(f;h)ubTH_-nZZgcBcbKp_#ZRP<!auV&+D|G(o>fM!9Ce*}$zv{q"
    "^I6Y_#TON?({cm!6W)6#UXOf@!asZ7YdaV{VC~_;j922}nRvNk6#m(J^c=aT#gA>JE(8SHps#KNTunZd*wz|{#VGvo-`;h;2"
    ";)8UMYyq@X&>iU&*9tFQ@9C*DRz?Vww_djc-?_0Q$oOfO$7Q8LQDlp0DJHY+GTl+v^qqL!QHJ}CJK#*B@l*5blPS)5o^5Qn>"
    "^Z8r#$0=YX}c}a8gP}?41lelLQ!vdXO|v<;pzH|3Vxz;N*AG59@Z?^E;9rJfD?t%MFdt6VXJg5x<YyUTxD#(o?+=VoKAOgr5"
    "^{jc}VrKdrl&jZR`z0q^PBXJ}zULGb^9OL!_Re#vL>0oFA@Fe0*X!Oa)V{nbUQ-k8On2d(O94Xp4!x@hyp%%rmi%*CLo1l@="
    ">N+tEU7fdw*%3_U~reyWLa8?RtB9j;XnZ8{*x;JJHh#ipxHmUlX4Qs04Ni6%?n$6Ou0&IGS`1k&KThCN7=?KgZ{x46$p&$"
  ),
  "svg": (
    "c-qZfO_SR;n!az<{s&giA$B=#lfa9wOq{Cr$2eW-aZ+x_JIQ5>lBihQYPCyJ`|Gr)t(;SH+!`OJ_U1n9oN`(#*ZmRsB}-D22"
    "vJar5+1VGJ(Z#9)`R!Og9iW~0??O}*FObs&xfPQ{ezd&>8mg9-Fx%q&EXq<crpIz9t*?pUiupc!RtZt=E23=`v+kV1`)CJKc"
    "Nf{f;WTS^yU47?9M^(G8z2za+>}v|EK=NXnMCFpAUxb?jM{cKV2lj_s5?HN8>>}{5+V%qsiS#G9L5~zWV2X`f{9fr`LiFhQs"
    ">@f9U6b4(??inI><iK^hTH|2Zvz$)d=~;C+(*l`TIMMN#ojZwgEmrk}|^e>Wa=UtWywA55n4czO`@F3ty|IQ`8|JV}OwQ3}*"
    "eM$>UTJoxJCq?h!A=keL#Rd70(Oq26L@cY02HTdRod^x-f9wo2GN$?<^eHf+yv#ZJM>dSjs8ID**xDsnr#wvuU#7g_cIu6d_"
    "&hX;%;M3m+?+3%)VD@1Uyi3NtWVCXtmwt5iAql4O+3adKyBZ$`55`H{>s-X+-e<iyh~JH7S3z%Zmb?qZXTw2|CN_?HX*J}ZJ"
    "sYM)bq3?~e`yFoC(D0!)k}ZpkHO{p%TbWRj?ZUT?`K!{&g0jEyzrj}*{5!e<9EY&d^`QnZy%=dD41M~VjJPGtiZf|q!q}FoU"
    "=`O+4z)_WpiPa{$-s0rY;)|OMlWzoJ_|TXK5|{p=;6~THLt1Xm*EU-mt1=aVgwol|>{hVZCJj@r;V#ZIqFneLl*XW?K4Nmbc"
    "}U>UXTTwG61ovk=z<lA91ouqtAHYkx$h^;(SCttDcVNZAW_iBYd*o!_d9SZam}f$LS(M9b=5WV=P=$*6a|Z0@)eTa>OhYIc!"
    "_Z|T4P{LAL@NrpF=Jt@{|_6rH}C{txF!cZKRG8Cl<#a!-Xb?8p|BUhzt;Y139!wd$8A`Fh;7#t0X$6(?i5bp%yoj|-ZiOGv8"
    "P+kIrBfaW}35?!L96#Pm90tnEPwyp;pWaIx4T{HL;vo?41mc}QynE`s#8IHU1PI4Z@7!SYUgG%iUg9uNUVeHnas2dN;%HDj1"
    "``i~cqb6=1mfLO?<I}`<t0EketMs`Vt>7tIDWjBI1H4RpWaIxKfRYY8WfMg#6uw73B)^rc=yzMiK9Sy2@sB--lf9my~Oe3y~"
    "JUly!`ZD;`r&k#L=L53??1|@lGJ#3B<dn-b)+>%1eN7{PeCtew_ySbsFT?X^>y1L4KVE`E?rP*J+Snr$K(52KjXc<VP8hA7w"
    "y(lmYos2INN>kRN40ev|?EQ3m8k83At3p5vDR`B4VsM;VMCMIpwIvT(e3w{RFJFE71YI9__Ua5N|$gNcVgyc39b0`cyrcMC^"
    ">@)95%KfN=IA7$bA@y;-Ql!fD`cZTt!EF2Ar$6(?i5bp%yoj|;M>YZWyC@U`k!tv8P$M{hejvwzF<40LIetPE^Kgz<<pm+=>"
    "9s==BAl?bYyQkhc#*eb{5+EEuy$g&VW#RboE--$Sh2y7pf$^g(91V)cVB#SV?*!tVK)ieEU0~LaS$PQ%j-TEo#;>z*{CJlbz"
    "s|z()4Rm@bry~W#bYq>5QujI@$RX21@fa5$d6JWKT3i8C<XGP6v&TKAU{fh{3r$Tqm%)+XV39Vf&3^1@}m^Uk1`-X%7FYR1M"
    ";H`$d580KgxjoC<F4N49Jf%AV120{3rwRqYTK8G9W+7VEiZ%V*Drz$BTChhk^3)(z}J@rFRQQgW@rmcnHKhfp{kn?|yo>a1<"
    "yn0mAXqJHz-<7LFh94C6;xIDUF(7(dFw(V%z?CLRLuP9WY1#Ji{78OD#Y@)95%KfQB|A7$bA@y;=Rl!fD`caHI+EF2Ar$6(?"
    "i5bp%yoj|;M>YZcOk6C#M5RRYT3FFsUIDWhn#;>z*{Pa#3zs|zZpm+=>9s==BAl^OoE-`+Th2xi(#Q0Gbj$eD07(dFw(V%z?"
    "CLRLuP9WY<?b&nuk{CbA%1eN7{KhW@@}m^Uk5V8%N`d?+1@fa5$d6JWKT3i8C<XGP6v&TKAU{fh{3r$TqZG)GG9W+7fcz)}@"
    "}msMk1`-X%7FYR1M;H`$d580KgxjoC<F4N49Jf%AV11r{3sb>{3r{@i+2l$f%5XwyM^PWcMC^@;xU+b2*f*qcqb6=etNfX6e"
    "uqN!tv94gz=*+96#P8j2~s;_~|{u_)!*)2E}7A@eqi20`X2D-aYjmVb+gXc?l4XpWZpfud{Icc;^_u&cgB2JIDBS7LEqRV=("
    "a$h<5_<?x}ae_)!*)UtWaqqbwZ1_DmQ*%EHm0cnl^U0`X2D-cjw@bNnKVA7$kwKsbKmm&Eu{7LFh965~f%IDUGU7(dFw(V%z"
    "?CLRLuP9WY1#Ji{7CB~1k@)95%KfNoEAEiKklmhut3gkyAkRPQ$ev|_FQ3~WoDUctfKz@`0`B4hwM=6jWr9gg^2KiAM<VR_c"
    "AEiNllm_`x8stZ5kRPQ%ev}6JQ5xh&X^<bKL4K45`B56<N2w6wM_D*tyjwU7l$V#@EgUbsTR0jNkHN%4Al?bYJAruj)4PSEK"
    "zRuej-TEmj9+Kr`0*ZL{5lKAPwx@Nud{G8C?11}hd{g&h<8uDbBrHl;rQjnF@BVV<JX=!#*eaaG$<Z}iHAVE6Nq<Id-fc^IL"
    "42%@)95%zwwJOew2md$2(#CC=16=?}YKAEF2Ar$6(?i5bp%yoj|;M>YXrtl$DnN;rQuYVEiZx$B%b`@uMspKfMc#A7$ZaP&@"
    "_`4}o|m5bp%y-Ba%Z<40L}2@sB--WAA?QXoG{f&3^1@}m^Uk5V8%N`d?+1@fa5$d6JWKT3i8C<XGP6v&TKAU{fj{3s3bqcq5"
    "m(jY%dgZwBB@}o4!kJ2DNN`w3;4f3NjX8o9jqd<8H5RRALb%^onEF3T1EgS~Q%S-PTj+fpo91V)cVB#SV?*!uAPwzUy_)!*)"
    "UtST$kFs$5+H-{QqbwW^ipOB$ArS8b;vLnV{l+f~M}hJZARNE(i(&jI3&)RlhVi2;96!A?j2~s;Xiz)`6AyuSClK!h;@wm44"
    "C6;xc?l4XpWX@MM_D+2yc5QcvT*$LP8dJR!qK333??1|@lGJ#3B<dn-U;JJS$PQ%j-TEI#*eaa{CF1_Kgz=K)4Ra<Q5KE{#b"
    "Yq>5QujI@lGJ#J@qayew3A$0O9!QU4i^41@fa5$d6JWKT3i8C<XGP6v&TKAU{fh{3r$TqZDTSn1!Q2c?l4XpWZdduhSsEPJ{"
    "e94f5+W$gk5NzfObvIt}vcG{~>hAivIl{3rwRqYTK8G9W+7fcz)}@}msMk1`-X%7FYRW5Dg%bNn(OKgxjoD1-5%OoZ{HEF3T"
    "1EgS~Q%S-PTj+fpo91V)cVB#SV?*!tVK)n0u-NI3zyaWixPwx!lM_D+2yfcg+W#Rbgoniba3rB<EF_?G=#5;j_ClK$RdS@6v"
    "%F0WCaQyU67(dFw@#CE^ew2mdr+32mQ5KE{#bYq>5QujI@lGJ#J@rl)Kg!BWfN=cuE--$Sh2zJ&!1z%Xj-TEI#*eaaG$<Z}i"
    "HAVE6Nq;L@$RX2fmuIh<t0EketMS}zs|z(<6UC>It#~7?-JwJSvVRLkHN%4Al?bYyQkhY$dA$>KT3oAC=K$XG{}$AAU{fj{3"
    "s3bqcq5m(j45LJ;yH%@}o4!kJ2DN%7FYR1M;H`$d580KgxjoC<F4N49Jf%AV120{3rwRqYTK8G9W+7fcz+f@uQ+J!WdFEkQe"
    "hd5JRQrrFk33OY}C7Mnz;m5fO@hLeWns`u(JD11VH$0tMu$ekMTbX9A>tCP3<E0;GN>K<Z}#q<$tq>SqF^ekMTbX9A>tCP3<"
    "E0;GN>K<Z}#q<(Hd>gNWeer`bO=LV#HZb0hi2Bdy&K<eiPq<(Hd>gNWeer`bO=LV#HZb0hi2Bdz$LFyMAq<+Cc>K7cOe!)TN"
    "7aXL1!9nU59Hf51LFyM6kB?KBqe!`gkTNVmqU<j@3|r##Rln2k9|V)>_~I-{Z<sKqI9c4d+lwbJ<MBAoU;{BPZ<@TFmnT?Wo"
    "=#!=7o+Lj$>4no5tUJr5V54<U*8mAs4)Hg4C8J*>b|@f-#?g4<MH$$=v|x-MsfO^op_QA2cs0Ln~bL8czE#DcSld}K0iKr9y"
    "~bu?QbW?v%eh&!L3O$etj{F$HAvxC)4~tNpPMPl>|v|FdU5k7!2e0$vAkO1e0Vm`Sg$ZZ%&i5L6Cp;UHo|vzZ=c2f_I<(F-n"
    "3?d=`&ye|ay9Zlz|`JX1p@IjpQ$Bj@!hmWfAwk=CnKtr6p06)&r`0Lc`wN}-$=6tQqwlCnzD^Mcscf^yXEVB8%hK{o?7=|{U"
    "6a+qPHF_%q1WIuKjFs2e!miKD<x{QexK~agA|8XHMn@$!^7LBO1op23gOWQdg^m@bO`o?qm#DpcOYcXVcX*`C!@!tBu(YT0O"
    "YFxw{YFs2e8W%})<I2Oi;l{O$p_Rs!_Kv}=zc|{KVWOa1myOG+-mJUHs+X6Xce9`BqM)LMmIF&<fpA#`>FStKY;mMx*<<Ss$"
    "B1a&aPmfOxA8=z!+d4DF@l`D8oNp%^?7pi<Kt)Rq%H$kj%n2ZI-O1>0NN{n^NZf6Ux$tesE9x}T?MB_;a2k6S@cSa*75RR{f"
    "fWi$h{bZuMGf`{O>>ivaTg%#Nm8`6=f5sg%BcHDnYIFR#8v%V_oe+!;O8lB@WGaR$kt(W&%uOXXVtYXR;q#Vp>;GSshGkGAQ"
    "EgXZ=IEfk1TKKo<0C!Heq8#%=d}b5Xf~Ch+ycyQj}WT5pDWF^X!o5{8Di!WWLhNw!q@b4TGaY^m_aj=~kSRQQv!@K^ElWzf5"
    "S@Mo?mh)fuqWEV^?dz{h5D6yJ;nEw%?+WzJ8Mpjlges%v~d~rGIt=#^%i@|7d|K2{O%N}(ps+LWAm2E#dXexwi!d$5Quv99K"
    "v!AU&M2BoMZk~}RZdq4G7j>0hFsWN+s$S_m&ibs6XKMM7SBEKg5Kg8RxOqmNxXZeth|TLNyT}_un@rU#y)RTZ4B<>sHrUl>$"
    "{mD@sU>cnktc3hSEA^DvWwPxznY~t)ccWWruSRoLVLgTv9qWvc>}#)&C(m{{Yn=C+xsnXvAv&O^gsG0dcS(5H`V*;hI&8UMD"
    "LeAbI<E4yJ(%Mnx(4_x2!rCQ@P(zn<;k?E~b{awV2w1Th^5-T6K2O`Z!gybe8`CFlCi2iheh{Xr<TRxolXUziJ<%dVD7;qQA"
    "Fs)h@lByO~^zTWcn<1$W7-=0$7HE?S>S)GWQBnM7{!G%%A`;zDN<nq*N|=|$_~Q_a#N7W0nAGnM&awV84U;bdxoTWfsUf?L*"
    "=42!x-FWP6SUg=RHWe-2+%gw|3OgV#aGPS_1$JF(>WnHOa)|FkfK9i_fI&3CUsZm9Zj8jWo#5k2D5xkAE6;s)3si^2v-?GJ>"
    "^nx*6c}?toEm30S?>VC)!W=8Vvjf(0$wc;sB(KBrohh^5nbO)@eZ_^g-)o26D1Ah!F7a81m8+<WSFobnNpxk^MN};5i`b?&X"
    "p1Pe_~=R2o~|>|qf{6F^WT4Rth!jlz~qKEm?G2DmUpOI%fI#8hh#jM2Ge*P_h(nZ??3-yy&hjOE_l&;C@fmf{7y!_4tHxkB7"
    "4=pik08l0n1X05Nz>+EMI4py>ye+xAZGLQ5^`eQp+oiLvU5RU*oj;dfQ$u271Thc)eRho3EzSo0@0dB>>8Q@coY~Z}^uaO2a"
    "B7&hM~dZPqRgLWR`^F~5^z)$2}{LxR-$Fdem}3|{bbq7_F`kp3@Bf1-e~^#5LD|Mp{b{X})Bl9eTcQp-i9%X0k<v$_<jt~}g"
    "=yr5GWvp{CDX*$0-e)i|%ACK1?l{8_oLX&)A*xKFPaWo|*t4(QsXRoHD)|!&qw<#&HTT^2FPJd-FkGm-;v2#<}g1jJ6$rhW^"
    "508KQ+w9}XdQ(#J2Ak5dC&`{5S9%gsY^RAy9#NJCFIR*`)*?W*w%jn`-F|Er5{H_La06^ML2<zzmV;OEV7uY-((m(Pd-=u7l"
    "ntNXUVhiajH!(ZT~eg>rAReHk@BQSc~Yc2DN_4Uv=p$`#pgH9epM`D79!TGGZy~ue>oPCq*KBmZ6U!)exX>q50*7cZ|K1?pA"
    "L856%xTcSeCeo;SA6yq};|2PV%ePxvE`$Lu_TG;-1%?zzDt;>W)G_Um%w6)o5^hz8FvAv*5|oN9!v@qkLuZVu|V^Qe|zyQN<"
    "3Na@88^WIwh=6-AZI7%v`~L$R6}hd-Bnee`Vh@!{-aAYKIb0(P`M4JxByVpBbLyIsgC=(rcZnr6Fp%AG!gPk$ebZo8_U&8wd"
    "Aa&*XA#By|4Tj|a^hEv5Mi6XA%Fr=DZWPB%BS!P@cKVmvyLZ`yduVi)=3fcZ!m^~tC=#5O2Z(ztfBLRIWm!;FdJDDg-pR9_S"
    "%dY0#c>07CweKeH6-!ftO0;;fQj5o329+!!+<3Lzom5OZg*E9UX7%XItZ%9e)7kf`l^cq_lv}3##OG_fh3)NH^IJjH%>`YP{"
    "Zy9TuVNNkLKT$*lCYwu_046D{Xa4)HkKM|STi;ZUAK*BIROvnBZsQm&t=WUaSZ8OkDmYe@slIY^mh)Uu^1_2Wum}#TS{KzA>"
    "jL`-)=5GM|9UhFYHraZXH5vL~u0jT@FSU>*J*`i*{{Fuf{fOB7JR>5N1A33MpJKBCIDtiu=6sBqoc8ZJ}4~9DOM8tNC3MH5o"
    "-7(MQx;^bvOiU+n4IFL<Wg3!XWG=f)%WVjp5F!AFkZ1@{PE$o7H{9l=W<#j5rcYaFp_AHC}K^r{`(215_Is<1t|Do5;*hgub"
    "DPp#4sJNFQ);_Zo5IASLctt!!;R>={&^w6r3?P=99v?}GJRn?wW9V4sKK3X*`j;!mk>(E21I&4p?j&W5KuN5@o<xD!H9cI#^"
    "_`KOYcTt>SqC;wUSM2e(&mRBDF*1i{|LA2@93T|QhNFLW`rI{<<{q&#*;38(7p{kZ!l&FX_QDltzTU+P*DN~n2)#IhqxougK"
    "R8McvC861nC7e99lP?8s%9<K`-|hJu1T~<?5eeH=EyNVD4$+NwbsiVMXo8dM<=6N>tv2xvmu{OMzz+-9JwZ;K7EX8t&cf!&H"
    "a747}Z)Ab0i$gyNbtj8L~}hJN1%&AG65p(eabx=SPl3W{Z(oY1w=f-+lWpu2ZfS51*~XaP;)(<l85K-RGBUUR4-~?44tNL1K"
    "PZ!}20uMY7wAv_s+dDsAtGHf*HcGal=`S8mL8^G7G$$Uzdd*6P&VN-Z@N^_N|6G2ef_ytoNQ_l>AIMi<B8pc&OoFsed5ufP0"
    ")rPU_5b#ViX?j2Fzbaj|Cz-Vsb)@RfihI8E;*Sj!!J#JZlYEggLMb@=tCl4$yZi3N$Bie8%0)SDq3!{4+i%^Tvy2m0Y#)|sO"
    "E~2#Bq_Hk;g3)~=N<tE<(*&c8?ZBuz3>TyM?xEU@Zow_<kISO|vWu+Rlw{?_O)$D|L@Y50Q4@@ExdWr_FkFo0n|SK4V!j^N+"
    "LTkwEc1(Ou*&w+FE4I_(S0M@u+<;HsMuw$yT@k#T8!4+?5|`ov&=8D31znLetB^djP4uJh9dz0jLKc+x_cZ7P><1?hXTlO@$"
    "{Enh_u?ckmbc5I|RI+UiOV>!}3nR(@VIEM(eNd<N~<Iqq^zKgyp(MZm(;MXl=cI)RD=`di}7+dr@UCq+S49$F4JbAAnvvC|d"
    "V>B<(e$tRp*7zw)ZHaI%f4ti8A5le`x~RxkeL3(msehc6g8&bMDiV#4MliA2~v5574*Ievcf`01l#m&vXRCd;+6YK6#a-@z`"
    "7ZWHnSjc&tl<dxLI>E17PvH0?ZrtRVv4<Bx}y7!B{u)3SC_tQs5o4xM+V%MytdOv;W+RI$5L5@Pc@w<Bx-4}^L$oJ&oqac!R"
    "S#T#fW)Fk;cN={A)#3Q2lm^*}UnkjxiDdgTq*~=SI3Fr}1r3<DxN!5FQ1hX*5f`<UUfcv*^~!JV33K77YQU4A3%3?q^`9^)t"
    "EB9CjsmUHYLgUN7dP>Qxo1QhHkl!wFlmRHufNMIf2~)$rPSSImQFm1`pardrx!Bozm^v_!05gaHTFEB7Byc_OSPXz<W4<x?d"
    "OqV6=Z0wB(!I-eC=_BD^j%b*dRIMm0e)PWJ4(HYipFf*C&+K#}N~D<9_9PwW1=vd^?zXA9C0u6-SsOnr0tQp3FX;9{q6ScuB"
    "pCW%C5a8OwefkzXdgr2nte_-yd%@YOrlu?}G%O&EO5^6!3#!azkV_?m~-F*?O}Ay&@e<}#3sr=O9bb&;y)B!kNPjh!THJkJH"
    "+Hy)E@Kh<cI_etRk6E|P0xlLy7AYAgzcWvgl6nf(>kGA7Qn+!L9Atn(-9N(Wl2+rcp@M3c5_(H)jI-Eb&kyd3-lEu5SC^=KS"
    "+5EkFn_dA|PG_RR2_REFo5@;#jXIs_kz;cZsaDg~ZKmtkPb8Rvq`TpDu&ka6s9Q|eu?5L+j!1XYyV6R!i|^NKCtc>;>4r#m("
    "~HElL;Bim%+hIIA=2IS477HTT$|}S_H}747U?Rpf4ZAqK~>USd|4c6-9oyK<)E5Ok*)|Mk90Tq5!G~y1NuaDdfG_3j)l8i>q"
    "AzYjZ=Dpqz;9#|4@^oFypNG<R^pCyLjjriNy_8fc}3_0fx&%wN?QU9m*yLt5#Azb;vtnhq^qOYI*3=AvMyQ6|-x$cK&7q**<"
    "@E{KS!P+P;f~tp)D8CtR~XQ?j79h3@<D!>_+}ovKxw{KBm_q|AOpntK8H@i*21S#kDb8(O_y^_Z<<Ukhh!la&xf5#r^;H%AX"
    "nz70-hA5Wh@KAnAZ9Ijdflb`=y9Ijg&<i?6yTl%7nCRHV8xj0^X<M-FDv$@x)FON*{`+xirJRc0FL4I;tQ0=f>$*X8Bc@@Ev"
    "S5ec+>pc1I;?WMdXJb+&cSBpBmUhkEP}8}qJog8e@82im;Lf!<Q>3an=eM?uLObT1LpGZ;%X2=7vy@M-Pnp8ClquZ$*tBcP6"
    "gHi*%v1hmb~QeqUA>=O1t*Um1$Tm5m+vn}K_~9UXSc7f2+7wfBD=Nafoj)^$RL}o2$5IB56N#I2E&~zA=}?nsRS*zPE2;Kgv"
    "u_e1}cH_N+`atJXoE&IPw<RUfR{X^IKcyCp+eyLpGZ?U&(uQ2II<maWJ=)H)rs?tCMkf-bZu3vsD!<3sYPvXD<jUDGPztxu~"
    "v2!>26Dl<oB_u9Vf<94^1L<?ZUODXXUEaN<R9t2n*y_A>dEMO2RDWw<tn%WrLY5xHaXIb@^BKY9Adk^Rc@H&^y-Z5Ef`0%y;"
    "t_3YzxBA?wI$M0rW*Vh59&Fb=7*yb;(=~>-rK6O7^&Tu|2CU|%9`uOzgWSU;4)p31gsI~cCerwCuYVTSZDr~1R;+L<JGX39w"
    "{$+awn6-Icehb_hOw;qc#TcLVf4lInqO}=behb?ns7SVye%b{rbda&XQ&UiUZPu6H0@np^de&Dw+omaho=^CDgK;wY^!H&h9"
    "xS`cTJ<5<W`k<wTbVHRA)B5Je)`X{0i+f1SGxj&Tgxvixc*T{>9u)cehb@A<dDtI6Bl0?u+uQ1!?h`6ehb?aa>#bFzrJ%=Gh"
    "sE~ffu!RBTa+&B6t~(2i-yT^%A%4+z!(5ET8PGemmoOfFf!*z@uRi-z4rO-I`IUjl*6?&A*<}Kd{rq7he?f!OupQqqO!uyBx"
    "*Wg{DpOp>^WfhhaQAkKYHk&eGow#>pg^4wKPfeEYBr?%w3}Phb5XF25u^"
  ),
}


if __name__ == "__main__":
    try:
        bootstrap()
    except SystemExit as e:
        if e.code not in (None, 0) and not isinstance(e.code, int):
            print(e.code)
            input("\nKapatmak icin Enter'a basin...")
            sys.exit(1)
        raise
    except Exception as e:  # kurulum sırasında beklenmedik hata: pencere hemen kapanmasın
        print("\nKurulum hatasi:", e)
        input("\nKapatmak icin Enter'a basin...")
        sys.exit(1)

import cv2  # noqa: E402
import numpy as np  # noqa: E402
from PIL import Image, ImageDraw, ImageFont  # noqa: E402


# =====================================================================
#  AYARLAR  (donanıma göre değiştirilecek değerler)
# =====================================================================
@dataclass
class Config:
    # Kamera
    camera_index: int = 0          # 0: dahili kamera, 1: USB webcam
    frame_w: int = 640
    frame_h: int = 480
    hfov_deg: float = 60.0         # yatay görüş açısı (mesafe tahmini ve kalibrasyonsuz eşleme için)
    # Seri port
    baud: int = 115200
    # Servo (derece). Firmware'deki sınırların içinde kalmalı.
    pan_center: float = 90.0       # lazer kameranın baktığı yöne bakarken servo açıları
    tilt_center: float = 90.0
    pan_min: float = 20.0
    pan_max: float = 160.0
    tilt_min: float = 40.0
    tilt_max: float = 140.0
    pan_sign: int = -1             # kalibrasyonsuz eşlemenin yönü (kalibrasyon kendisi bulur)
    tilt_sign: int = 1
    servo_speed_dps: float = 300.0  # servonun yaklaşık hızı; kilit kararı için
    auto_fire_on_lock: bool = True  # hedefe her yeni kilitlenişte lazer 3 kez vurur
    servo_deadband_deg: float = 0.6  # hedef bundan az oynarsa servo yerinde kalır (titremeyi keser)
    # Takip filtresi
    alpha: float = 0.55            # konum kazancı (büyük = hızlı ama titrek)
    beta: float = 0.12             # hız kazancı
    lead_s: float = 0.10           # gecikme telafisi için ileri tahmin süresi
    max_lead_px: float = 60.0
    gate_px: float = 160.0         # takipteki hedefin kareler arası en fazla sıçraması
    # Durum makinesi
    lost_hold_s: float = 0.4       # bu kadar süre görünmezse hedef kayıp
    home_after_s: float = 2.0      # kayıptan sonra merkeze dönüş süresi
    lock_time_s: float = 0.6       # kilit için kesintisiz takip süresi
    lock_angle_deg: float = 1.5    # kilit için kabul edilen nişan hatası
    # Mesafe
    distance_source: str = "auto"  # "camera" | "sensor" | "auto" (HC-SR04 ölçüm veriyorsa o)
    aruco_size_cm: float = 10.0    # basılı ArUco etiketinin kenarı
    color_target_cm: float = 20.0  # top/balon çapı
    person_height_cm: float = 170.0
    # Tespit
    color_min_area: int = 300
    motion_min_area: int = 900
    person_min_score: float = 0.4
    # Güvenlik
    laser_on_person: bool = False  # insan modunda lazer varsayılan KAPALI (göz güvenliği)
    # Kalibrasyon taraması
    cal_span_pan: float = 18.0
    cal_span_tilt: float = 12.0
    cal_min_delta: int = 45


# =====================================================================
#  ARDUINO HABERLEŞMESİ
# =====================================================================
FLAG_LASER = 0x01
FLAG_MUTE = 0x02
FLAG_FIRE = 0x04  # Arduino'da 0->1 geçişi lazeri 3 kez vurdurur
FIRE_SECONDS = 7 * 0.22  # Arduino'daki vuruş dizisinin süresi


def checksum(body):
    x = 0
    for b in body.encode("ascii"):
        x ^= b
    return x


def encode_packet(pan, tilt, state, flags, x, y, dist_cm):
    """$pan10,tilt10,durum,bayrak,x,y,mesafe*XOR\\n  (firmware'deki açıklamayla aynı)."""
    x = max(0, min(9999, int(x)))
    y = max(0, min(9999, int(y)))
    dist_cm = max(-1, min(9999, int(dist_cm)))
    body = f"{round(pan * 10)},{round(tilt * 10)},{int(state)},{int(flags)},{x},{y},{dist_cm}"
    return f"${body}*{checksum(body):02X}\n".encode("ascii")


def parse_line(line):
    parts = line.strip().split(",")
    if parts[0] == "R":
        return ("ready", None)
    if parts[0] == "D" and len(parts) == 2:
        try:
            return ("dist", int(parts[1]))
        except ValueError:
            return None
    return None


LOG = collections.deque(maxlen=60)  # arayüzdeki "GÜNLÜK": bağlantı, Arduino mesajları, yükleme, hatalar


def log(msg):
    LOG.append(time.strftime("%H:%M:%S ") + msg)
    try:
        print(msg)
    except UnicodeEncodeError:
        print(msg.encode("ascii", "replace").decode())


class SimLink:
    """Arduino yokken kullanılan sahte bağlantı."""

    def __init__(self, reason=""):
        self.name = "SİMÜLASYON"
        self.reason = reason
        self.last_packet = b""
        self.sensor_cm = None

    def send(self, pan, tilt, state, flags, x, y, dist_cm):
        self.last_packet = encode_packet(pan, tilt, state, flags, x, y, dist_cm)

    def close(self):
        pass


class SerialLink:
    def __init__(self, port, baud):
        import serial

        self.name = port
        self.reason = ""
        self.sensor_cm = None
        self.firmware_ok = False
        self.failed = False  # yazma hatası: USB koptu, ana döngü yeniden bağlanır
        self.other_text = ""  # kartta başka program varsa onun yazdığı ilk satır
        self._recent = []
        self._sensor_time = 0.0
        self._ser = serial.Serial(port, baud, timeout=0.2, write_timeout=0.2)
        self._ready = threading.Event()
        self._stop = False
        threading.Thread(target=self._reader, daemon=True).start()
        # Uno, port açılınca resetlenir; açılış testi bitip "R" gelene kadar bekle.
        if self._ready.wait(6.0):
            self.firmware_ok = True
            log(f"{port}: Arduino hazır, kod çalışıyor")
        else:
            if self.other_text:
                log(f"{port}: kartta başka bir program var ({self.other_text}). Kod yükle ile bu projenin kodunu yükleyin")
            else:
                log(f"{port}: Arduino cevap vermedi, kodu yüklü olmayabilir (U ile yükle)")

    def _reader(self):
        while not self._stop:
            try:
                raw = self._ser.readline()
            except Exception:
                return
            if not raw:
                if time.monotonic() - self._sensor_time > 1.0:
                    self.sensor_cm = None
                continue
            text = raw.decode("ascii", "ignore").strip()
            msg = parse_line(text)
            if not msg:
                if text:
                    if not self.other_text:
                        self.other_text = text[:40]
                    log("Arduino: " + text[:60])
                continue
            if msg[0] == "ready":
                self._ready.set()
            elif msg[0] == "dist":
                self._sensor_time = time.monotonic()
                self.sensor_cm = self._filter_sensor(msg[1])

    def _filter_sensor(self, cm):
        """Son 5 ölçümün ortancası: HC-SR04'ün tek tük saçma değerlerini eler."""
        self._recent = (self._recent + [cm])[-5:]
        valid = sorted(v for v in self._recent if v >= 0)
        if len(valid) < 3:  # çoğu ölçüm yankısız: menzil dışında ya da sensör yok
            return None
        return valid[len(valid) // 2]

    def send(self, pan, tilt, state, flags, x, y, dist_cm):
        try:
            self._ser.write(encode_packet(pan, tilt, state, flags, x, y, dist_cm))
        except Exception as e:
            if not self.failed:
                log(f"{self.name}: bağlantı koptu ({type(e).__name__}). USB bir an gitti: çoğunlukla servolar "
                    f"Arduino'nun 5V'undan beslendiği için. Yeniden bağlanılıyor...")
            self.failed = True

    def close(self):
        self._stop = True
        try:
            self._ser.close()
        except Exception:
            pass


ARDUINO_HINTS = ("arduino", "ch340", "ch341", "usb-serial", "usb serial", "cp210", "ftdi", "wch")


def list_serial_ports():
    """Bilgisayardaki seri portlar: [(COM5, 'Arduino Uno', arduino_mu), ...]"""
    try:
        from serial.tools import list_ports
        found = list_ports.comports()
    except Exception:
        return []
    out = []
    for p in found:
        desc = (p.description or "").strip()
        if desc.endswith(f"({p.device})"):          # Windows: "Arduino Uno (COM5)" -> "Arduino Uno"
            desc = desc[: -len(p.device) - 2].strip()
        if not desc or desc.lower() == "n/a":
            desc = "bilinmeyen aygıt"
        text = (desc + " " + (p.manufacturer or "")).lower()
        out.append((p.device, desc, any(k in text for k in ARDUINO_HINTS)))
    num = lambda d: int("".join(ch for ch in d if ch.isdigit()) or 0)
    return sorted(out, key=lambda t: (not t[2], num(t[0]), t[0]))


def find_port(ports=None):
    """Otomatik bulma: Arduino'ya benzeyen port; tek port varsa o. Bulamazsa None."""
    ports = list_serial_ports() if ports is None else ports
    hits = [d for d, _, ard in ports if ard]
    if hits:
        return hits[0]
    return ports[0][0] if len(ports) == 1 else None


# ---------------------------------------------------------------------
#  Arduino'ya kod yükleme: Uno'nun önyükleyicisiyle (STK500v1) doğrudan konuşur,
#  Arduino IDE ya da avrdude gerekmez. Yüklenen kod bu dosyaya gömülü (en altta).
# ---------------------------------------------------------------------
def parse_intel_hex(text):
    mem, base = {}, 0
    for line in text.splitlines():
        line = line.strip()
        if not line.startswith(":"):
            continue
        b = bytes.fromhex(line[1:])
        if sum(b) & 0xFF:
            raise ValueError("hex dosyası bozuk (sağlama hatası)")
        n, addr, typ, data = b[0], (b[1] << 8) | b[2], b[3], b[4:4 + b[0]]
        if typ == 0:
            for i, v in enumerate(data):
                mem[base + addr + i] = v
        elif typ == 1:
            break
        elif typ == 2:
            base = ((data[0] << 8) | data[1]) << 4
        elif typ == 4:
            base = ((data[0] << 8) | data[1]) << 16
    if not mem:
        raise ValueError("hex dosyası boş")
    img = bytearray(b"\xff" * (max(mem) + 1))
    for a, v in mem.items():
        img[a] = v
    return bytes(img)


class STK500:
    """Arduino Uno / Nano önyükleyicisi (optiboot) ile konuşan en küçük STK500v1 istemcisi."""
    PAGE = 128

    def __init__(self, ser):
        self.ser = ser

    def cmd(self, body, nresp=0, timeout=0.6):
        self.ser.timeout = timeout
        self.ser.write(bytes(body) + b"\x20")
        r = self.ser.read(2 + nresp)
        if len(r) != 2 + nresp or r[0] != 0x14 or r[-1] != 0x10:
            got = r.hex(" ") if r else "hiçbir şey"
            raise IOError(f"önyükleyici yanıt vermedi (komut 0x{body[0]:02X}, gelen: {got})")
        return r[1:-1]

    def drain(self, quiet=0.08):
        """Kuyrukta (geç gelmiş) ne varsa at: hat 'quiet' sn sessiz kalana kadar oku."""
        self.ser.timeout = quiet
        while self.ser.read(256):
            pass

    def sync(self, tries=10):
        """Önyükleyiciyi yakala. Cevap geç gelebilir ya da önceki denemelerin cevaplarıyla
        karışabilir: gelen her şey biriktirilir, içinde '14 10' görülürse kabul edilir,
        sonra birkaç kez teyit edilip kuyruk boşaltılır. self.seen tanı için saklanır."""
        self.seen = bytearray()
        for _ in range(tries):
            self.ser.write(b"\x30\x20")
            self.ser.timeout = 0.25
            got = self.ser.read(64)
            self.seen += got
            if b"\x14\x10" not in got:
                continue
            time.sleep(0.05)
            self.drain()
            good = 0
            for _ in range(3):
                self.ser.write(b"\x30\x20")
                self.ser.timeout = 0.3
                if self.ser.read(2) == b"\x14\x10":
                    good += 1
            self.drain()
            if good >= 1:
                return True
        return False

    def describe_seen(self):
        b = bytes(self.seen)
        if not b:
            return "karttan hiçbir bayt gelmedi (reset olmuyor ya da hız yanlış)"
        text = b.decode("ascii", "replace")
        if any(w in text for w in ("READY", "HEDEF", "D,")):
            return f"kart resetlendi ama önyükleyici yerine yüklü program çalıştı ({text.strip()[:24]!r})"
        return f"{len(b)} bayt geldi ama önyükleyici cevabı yok: {b[:12].hex(' ')}"

    def signature(self):
        last = None
        for _ in range(3):
            try:
                return self.cmd([0x75], 3)
            except IOError as e:
                last = e
                self.drain()
                self.ser.write(b"\x30\x20")  # yeniden hizala
                self.drain()
        raise last


def upload_firmware(port, image, progress=lambda frac, msg: None):
    """image: ham program baytları. Hata olursa açıklamalı IOError fırlatır."""
    import serial

    notes = []
    for baud, attempt in ((115200, 1), (57600, 1), (115200, 2), (57600, 2)):  # Uno 115200, eski Nano 57600
        progress(0.0, f"{port} resetleniyor ({baud}, deneme {attempt})")
        ser = serial.Serial()
        ser.port, ser.baudrate, ser.timeout = port, baud, 0.2
        ser.dtr = ser.rts = False
        try:
            ser.open()
        except Exception as e:
            raise IOError(f"{port} açılamadı ({e}). Başka bir program (Arduino IDE, seri monitör) portu kullanıyor olabilir.")
        try:
            time.sleep(0.25)
            ser.dtr = ser.rts = True  # DTR darbesi kartı resetler, önyükleyici ~1 sn dinler
            time.sleep(0.05)
            stk = STK500(ser)
            if not stk.sync():
                note = f"{baud} bps: {stk.describe_seen()}"
                notes.append(note)
                log("  " + note)
                continue
            log(f"  {baud} bps: önyükleyici bulundu")
            sig = stk.signature()
            if sig != b"\x1e\x95\x0f":
                raise IOError(f"kart ATmega328P değil (imza {sig.hex()}); Arduino Uno ya da Nano gerekli")
            stk.cmd([0x50])
            pages = range(0, len(image), STK500.PAGE)
            total = 2 * len(pages)
            for i, a in enumerate(pages):
                page = image[a:a + STK500.PAGE]
                stk.cmd([0x55, (a // 2) & 0xFF, (a // 2) >> 8])
                stk.cmd([0x64, 0, len(page), 0x46, *page], timeout=1.0)
                progress((i + 1) / total, f"yazılıyor {a + len(page)}/{len(image)} bayt")
            for i, a in enumerate(pages):
                page = image[a:a + STK500.PAGE]
                stk.cmd([0x55, (a // 2) & 0xFF, (a // 2) >> 8])
                if stk.cmd([0x74, 0, len(page), 0x46], len(page)) != page:
                    raise IOError(f"doğrulama hatası, adres {a}. Tekrar deneyin.")
                progress((len(pages) + i + 1) / total, "doğrulanıyor")
            stk.cmd([0x51])
            return len(image)
        finally:
            ser.close()
    hint = "Kabloyu çıkarıp takın; olmazsa yüklemeye basar basmaz karttaki RESET düğmesine bir kez basın."
    if notes and all("yüklü program çalıştı" in n for n in notes):
        hint = "Reset çalışıyor ama önyükleyici cevap vermiyor: kartın önyükleyicisi bozuk/farklı olabilir."
    raise IOError(f"önyükleyiciye ulaşılamadı. {hint}")


class Uploader:
    """Yüklemeyi arka planda yapar; arayüz bu sırada donmaz ve ilerlemeyi gösterir."""

    def __init__(self):
        self.busy, self.frac, self.msg, self.result, self.port = False, 0.0, "", None, None

    def start(self, port):
        self.busy, self.frac, self.msg, self.result, self.port = True, 0.0, "başlıyor", None, port
        threading.Thread(target=self._run, daemon=True).start()

    def _progress(self, frac, msg):
        self.frac, self.msg = frac, msg

    def _run(self):
        log(f"Kod yükleme başladı: {self.port}")
        try:
            n = upload_firmware(self.port, parse_intel_hex(embedded("hex")), self._progress)
            self.result = (True, f"Kod yüklendi ({n} bayt): {self.port}")
        except Exception as e:
            self.result = (False, f"Yükleme başarısız: {e}")
        log(self.result[1])
        self.busy = False


def open_schema():
    """Şemayı HTML sayfasına koyup varsayılan tarayıcıda açar (.svg her bilgisayarda tarayıcıyla açılmayabilir)."""
    path = os.path.join(tempfile.gettempdir(), "hedef_takip_baglanti_semasi.html")
    page = ('<!doctype html><html lang="tr"><head><meta charset="utf-8"><title>Bağlantı şeması</title>'
            '<style>body{margin:0;background:#fff}svg{display:block;width:100vw;height:auto;max-height:none}</style>'
            '</head><body>' + embedded("svg") + '</body></html>')
    with open(path, "w", encoding="utf-8") as f:
        f.write(page)
    try:
        if sys.platform == "win32":
            os.startfile(path)  # .html her zaman varsayılan tarayıcıda açılır
        else:
            webbrowser.open("file://" + path)
    except Exception:
        webbrowser.open("file:///" + path.replace(os.sep, "/"))
    return path


def export_files(folder):
    os.makedirs(folder, exist_ok=True)
    out = {"hedef_takip.ino": FIRMWARE_INO, "baglanti_semasi.svg": embedded("svg"), "hedef_takip.hex": embedded("hex")}
    paths = []
    for name, text in out.items():
        sub = os.path.join(folder, "hedef_takip") if name.endswith(".ino") else folder
        os.makedirs(sub, exist_ok=True)
        path = os.path.join(sub, name)
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
        paths.append(path)
    return paths


# =====================================================================
#  HEDEF TESPİTİ
# =====================================================================
@dataclass
class Detection:
    ax: float            # nişan noktası
    ay: float
    box: tuple           # (x, y, w, h)
    size_px: float       # gerçek boyutu bilinen ölçünün piksel karşılığı
    size_cm: float       # o ölçünün gerçek boyutu; 0 ise mesafe hesaplanmaz
    score: float
    label: str = ""


class ColorDetector:
    """Renkli nesne (top, balon). Hazır renklerden biri ya da görüntüden seçilen renk takip edilir."""

    name = "RENK"
    # tuş: (ad, (ton_merkezi, ton_toleransı, en_az_doygunluk, en_az_parlaklık))  - OpenCV HSV, ton 0-179
    PRESETS = {"r": ("Kırmızı", (0, 10, 120, 80)),
               "g": ("Yeşil", (60, 20, 80, 50)),
               "b": ("Mavi", (110, 14, 100, 50))}

    def __init__(self, cfg, hsv_range=None, color_name=None):
        self.cfg = cfg
        if hsv_range:
            self.hsv_range, self.color_name = tuple(hsv_range), color_name or "Özel"
        else:
            self.color_name, self.hsv_range = self.PRESETS["r"]
        self._kernel = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5, 5))

    def use_preset(self, key):
        self.color_name, self.hsv_range = self.PRESETS[key]
        return self.hsv_range

    def swatch_bgr(self):
        """Seçili rengin ekranda gösterilecek örneği."""
        hsv = np.uint8([[[self.hsv_range[0], 220, 230]]])
        return tuple(int(v) for v in cv2.cvtColor(hsv, cv2.COLOR_HSV2BGR)[0, 0])

    def pick(self, frame, x, y):
        h, w = frame.shape[:2]
        x0, x1 = max(0, x - 5), min(w, x + 6)
        y0, y1 = max(0, y - 5), min(h, y + 6)
        hsv = cv2.cvtColor(frame[y0:y1, x0:x1], cv2.COLOR_BGR2HSV).reshape(-1, 3).astype(np.float32)
        ang = hsv[:, 0] * (np.pi / 90.0)  # ton dairesel (kırmızı 0 ve 179'da): açı ortalaması
        hue = (np.degrees(np.arctan2(np.sin(ang).mean(), np.cos(ang).mean())) / 2.0) % 180
        s, v = np.median(hsv[:, 1]), np.median(hsv[:, 2])
        self.hsv_range = (int(round(hue)) % 180, 10, int(max(50, s - 70)), int(max(40, v - 90)))
        self.color_name = "Özel"
        return self.hsv_range

    def mask(self, frame):
        hc, ht, smin, vmin = self.hsv_range
        hsv = cv2.cvtColor(cv2.GaussianBlur(frame, (5, 5), 0), cv2.COLOR_BGR2HSV)
        lo, hi = hc - ht, hc + ht
        if lo < 0 or hi > 179:
            m = cv2.inRange(hsv, (lo % 180, smin, vmin), (179, 255, 255))
            m |= cv2.inRange(hsv, (0, smin, vmin), (hi % 180, 255, 255))
        else:
            m = cv2.inRange(hsv, (lo, smin, vmin), (hi, 255, 255))
        m = cv2.morphologyEx(m, cv2.MORPH_OPEN, self._kernel)
        return cv2.morphologyEx(m, cv2.MORPH_CLOSE, self._kernel)

    def detect(self, frame):
        contours, _ = cv2.findContours(self.mask(frame), cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
        out = []
        for c in contours:
            area = cv2.contourArea(c)
            if area < self.cfg.color_min_area:
                continue
            (cx, cy), r = cv2.minEnclosingCircle(c)
            out.append(Detection(cx, cy, cv2.boundingRect(c), 2 * r, self.cfg.color_target_cm, area, "renk"))
        return out


class ArucoDetector:
    """Basılı ArUco etiketi (4x4_50). Boyutu bilindiği için en doğru mesafeyi verir."""

    name = "ARUCO"

    def __init__(self, cfg):
        self.cfg = cfg
        dictionary = cv2.aruco.getPredefinedDictionary(cv2.aruco.DICT_4X4_50)
        self._det = cv2.aruco.ArucoDetector(dictionary, cv2.aruco.DetectorParameters())

    def detect(self, frame):
        corners, ids, _ = self._det.detectMarkers(cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY))
        out = []
        if ids is None:
            return out
        for quad, mid in zip(corners, ids.flatten()):
            p = quad.reshape(4, 2)
            side = float(np.mean(np.linalg.norm(p - np.roll(p, -1, axis=0), axis=1)))
            cx, cy = p.mean(axis=0)
            out.append(Detection(float(cx), float(cy), cv2.boundingRect(p.astype(np.int32)),
                                 side, self.cfg.aruco_size_cm, side, f"id{int(mid)}"))
        return out


class PersonDetector:
    """İnsan (OpenCV HOG). Ayakta, gövdesi görünen kişide çalışır. Nişan noktası göğüs."""

    name = "INSAN"
    WIDTH = 416

    def __init__(self, cfg):
        self.cfg = cfg
        self._hog = cv2.HOGDescriptor()
        self._hog.setSVMDetector(cv2.HOGDescriptor_getDefaultPeopleDetector())

    def detect(self, frame):
        scale = frame.shape[1] / self.WIDTH
        small = cv2.resize(frame, (self.WIDTH, int(round(frame.shape[0] / scale))))
        rects, weights = self._hog.detectMultiScale(small, winStride=(8, 8), padding=(8, 8), scale=1.05)
        out = []
        for (x, y, w, h), score in zip(rects, np.ravel(weights)):
            if score < self.cfg.person_min_score:
                continue
            x, y, w, h = x * scale, y * scale, w * scale, h * scale
            out.append(Detection(x + w / 2, y + 0.35 * h, (int(x), int(y), int(w), int(h)),
                                 0.85 * h, self.cfg.person_height_cm, float(score), "insan"))
        return out


class MotionDetector:
    """Hareket eden her şey (arka plan çıkarma). Kamera sabit olmalı; mesafe hesaplanmaz."""

    name = "HAREKET"

    def __init__(self, cfg):
        self.cfg = cfg
        self._bg = cv2.createBackgroundSubtractorMOG2(history=300, varThreshold=40, detectShadows=False)
        self._kernel = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (7, 7))

    def detect(self, frame):
        m = self._bg.apply(cv2.GaussianBlur(frame, (5, 5), 0))
        m = cv2.morphologyEx(m, cv2.MORPH_OPEN, self._kernel)
        m = cv2.dilate(m, self._kernel, iterations=2)
        contours, _ = cv2.findContours(m, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
        out = []
        for c in contours:
            area = cv2.contourArea(c)
            if area < self.cfg.motion_min_area:
                continue
            x, y, w, h = cv2.boundingRect(c)
            out.append(Detection(x + w / 2, y + h / 2, (x, y, w, h), 0, 0, area, "hareket"))
        return out


# =====================================================================
#  PİKSEL -> SERVO AÇISI, KALİBRASYON, MESAFE
# =====================================================================
class Store:
    """Kalibrasyon sonuçlarını JSON dosyasında tutar."""

    def __init__(self, path):
        self.path = path
        self.data = {}
        if path and os.path.exists(path):
            try:
                with open(path, "r", encoding="utf-8") as f:
                    self.data = json.load(f)
            except (OSError, ValueError):
                print("UYARI: ayar dosyasi okunamadi, varsayilanlar kullaniliyor:", path)

    def get(self, key, default=None):
        return self.data.get(key, default)

    def set(self, key, value):
        self.data[key] = value
        if self.path:
            with open(self.path, "w", encoding="utf-8") as f:
                json.dump(self.data, f, indent=2)


def focal_px(cfg, store=None):
    """Odak uzaklığı (piksel). Ölçülmüşse onu, yoksa görüş açısından hesaplananı verir."""
    if store is not None and store.get("focal_px"):
        return float(store.get("focal_px"))
    return (cfg.frame_w / 2) / math.tan(math.radians(cfg.hfov_deg) / 2)


def estimate_distance_cm(size_px, size_cm, f_px):
    """İğne deliği kamera modeli: mesafe = f * gerçek_boyut / piksel_boyut."""
    if size_px <= 0 or size_cm <= 0:
        return None
    return f_px * size_cm / size_px


def find_laser_dot(off, on, min_delta=45):
    """Lazer kapalı ve açık iki karenin farkından lazer noktasını bulur."""
    diff = cv2.subtract(on, off).max(axis=2)
    diff = cv2.GaussianBlur(diff, (7, 7), 0)
    _, peak, _, (px, py) = cv2.minMaxLoc(diff)
    if peak < min_delta:
        return None
    r = 12
    x0, y0 = max(0, px - r), max(0, py - r)
    patch = diff[y0:py + r + 1, x0:px + r + 1].astype(np.float32)
    patch[patch < 0.5 * peak] = 0
    m = cv2.moments(patch)
    if m["m00"] <= 0:
        return float(px), float(py)
    return x0 + m["m10"] / m["m00"], y0 + m["m01"] / m["m00"]


class Mapper:
    """Görüntüdeki (x, y) noktasına lazeri götüren (pan, tilt) açıları.

    Kalibrasyon yoksa kamera ile lazer aynı yöne bakıyor varsayılır (kaba).
    Kalibrasyon varsa ölçülen noktalara oturtulmuş 2. derece polinom kullanılır.
    """

    def __init__(self, cfg, store=None):
        self.cfg = cfg
        self.store = store
        self.coef = None
        self.fit_f = None
        saved = store.get("mapping") if store else None
        if saved and saved.get("w") == cfg.frame_w and saved.get("h") == cfg.frame_h:
            self.coef = (np.array(saved["pan"]), np.array(saved["tilt"]))
            self.fit_f = float(saved["f"])

    @property
    def calibrated(self):
        return self.coef is not None

    def _features(self, x, y, n):
        # Pikseli önce kamera açısına çevir; servo açısıyla ilişki neredeyse doğrusal olur.
        u = np.degrees(np.arctan((np.asarray(x, dtype=float) - self.cfg.frame_w / 2) / self.fit_f)) / 30.0
        v = np.degrees(np.arctan((np.asarray(y, dtype=float) - self.cfg.frame_h / 2) / self.fit_f)) / 30.0
        return np.stack([np.ones_like(u), u, v, u * v, u * u, v * v][:n], axis=-1)

    def map(self, x, y):
        if self.coef is None:
            f = focal_px(self.cfg, self.store)
            pan = self.cfg.pan_center + self.cfg.pan_sign * math.degrees(math.atan((x - self.cfg.frame_w / 2) / f))
            tilt = self.cfg.tilt_center + self.cfg.tilt_sign * math.degrees(math.atan((y - self.cfg.frame_h / 2) / f))
            return pan, tilt
        cp, ct = self.coef
        feat = self._features(x, y, len(cp))
        return float(feat @ cp), float(feat @ ct)

    MAX_RMS_DEG = 2.0  # bundan kötü oturan kalibrasyon kaydedilmez (yanlış nokta bulunmuştur)

    def fit(self, points):
        """points: [(x, y, pan, tilt), ...]. Ortalama karekök hatayı (derece) döndürür.

        Hata MAX_RMS_DEG'den büyükse eşleme değiştirilmez ve ValueError verilir.
        """
        if len(points) < 4:
            raise ValueError("Kalibrasyon icin en az 4 nokta gerekli")
        pts = np.asarray(points, dtype=float)
        n = 6 if len(points) >= 7 else 4
        old_f = self.fit_f
        self.fit_f = focal_px(self.cfg, self.store)
        a = self._features(pts[:, 0], pts[:, 1], n)
        cp = np.linalg.lstsq(a, pts[:, 2], rcond=None)[0]
        ct = np.linalg.lstsq(a, pts[:, 3], rcond=None)[0]
        rms = float(np.sqrt(np.mean((a @ cp - pts[:, 2]) ** 2 + (a @ ct - pts[:, 3]) ** 2)))
        if rms > self.MAX_RMS_DEG:
            self.fit_f = old_f
            raise ValueError(f"hata {rms:.1f}° çok büyük")
        self.coef = (cp, ct)
        if self.store:
            self.store.set("mapping", {"w": self.cfg.frame_w, "h": self.cfg.frame_h, "f": self.fit_f,
                                       "pan": cp.tolist(), "tilt": ct.tolist(), "rms_deg": rms})
        return rms

    def clear(self):
        self.coef = None
        if self.store:
            self.store.set("mapping", None)


# =====================================================================
#  TAKİP: filtre, aday seçimi, ARAMA / TAKİP / KİLİT durum makinesi
# =====================================================================
class State(IntEnum):
    ARAMA = 0    # hedef yok: yeşil LED
    TAKIP = 1    # hedef görüldü: kırmızı LED yanıp söner
    KILIT = 2    # lazer hedefte: kırmızı sabit, hızlı bip
    SERVIS = 3   # manuel / kalibrasyon


class AlphaBeta2D:
    """Sabit hız modeliyle konum ve hız kestiren filtre (sabit kazançlı Kalman)."""

    def __init__(self, alpha, beta):
        self.alpha, self.beta = alpha, beta
        self.x = self.y = self.vx = self.vy = 0.0

    def reset(self, x, y):
        self.x, self.y, self.vx, self.vy = x, y, 0.0, 0.0

    def update(self, x, y, dt):
        dt = max(dt, 1e-3)
        px, py = self.x + self.vx * dt, self.y + self.vy * dt
        rx, ry = x - px, y - py
        self.x, self.y = px + self.alpha * rx, py + self.alpha * ry
        self.vx += self.beta * rx / dt
        self.vy += self.beta * ry / dt

    def predict(self, lead, max_shift):
        dx, dy = self.vx * lead, self.vy * lead
        d = math.hypot(dx, dy)
        if d > max_shift:
            dx, dy = dx * max_shift / d, dy * max_shift / d
        return self.x + dx, self.y + dy


@dataclass
class Result:
    state: State
    pan: float
    tilt: float
    x: int = 0
    y: int = 0
    dist_cm: int = -1
    cam_cm: float = None
    laser_ok: bool = False
    aim_error_deg: float = 0.0
    det: object = None
    candidates: list = field(default_factory=list)


class Tracker:
    def __init__(self, cfg, mapper, detector, store=None):
        self.cfg = cfg
        self.mapper = mapper
        self.store = store
        self.filter = AlphaBeta2D(cfg.alpha, cfg.beta)
        self.pan = self.servo_pan = cfg.pan_center
        self.tilt = self.servo_tilt = cfg.tilt_center
        self.set_detector(detector)

    def set_detector(self, detector):
        self.detector = detector
        self.active = False
        self.state = State.ARAMA
        self.first_seen = self.last_seen = 0.0
        self.lost_at = None
        self.last_time = None
        self.cam_cm = None

    def _select(self, dets):
        if not dets:
            return None
        if not self.active:
            return max(dets, key=lambda d: d.score)
        best = min(dets, key=lambda d: math.hypot(d.ax - self.filter.x, d.ay - self.filter.y))
        if math.hypot(best.ax - self.filter.x, best.ay - self.filter.y) > self.cfg.gate_px:
            return None
        return best

    def _distance(self, det, sensor_cm):
        cam = estimate_distance_cm(det.size_px, det.size_cm, focal_px(self.cfg, self.store)) if det else None
        if cam is not None:
            self.cam_cm = cam if self.cam_cm is None else 0.7 * self.cam_cm + 0.3 * cam
        src = self.cfg.distance_source
        if src == "sensor":
            return sensor_cm
        if src == "camera":
            return self.cam_cm
        return sensor_cm if sensor_cm is not None else self.cam_cm

    def step(self, frame, now, sensor_cm=None):
        cfg = self.cfg
        dt = 0.033 if self.last_time is None else max(1e-3, now - self.last_time)
        self.last_time = now

        dets = self.detector.detect(frame)
        det = self._select(dets)
        if det:
            if self.active:
                self.filter.update(det.ax, det.ay, dt)
            else:
                self.filter.reset(det.ax, det.ay)
                self.first_seen = now
                self.active = True
                self.cam_cm = None
            self.last_seen = now
        elif self.active and now - self.last_seen > cfg.lost_hold_s:
            self.active = False
            self.lost_at = now

        step = cfg.servo_speed_dps * dt  # servonun tahmini gerçek konumu
        self.servo_pan += max(-step, min(step, self.pan - self.servo_pan))
        self.servo_tilt += max(-step, min(step, self.tilt - self.servo_tilt))

        if not self.active:
            self.state = State.ARAMA
            if self.lost_at is None or now - self.lost_at > cfg.home_after_s:
                self.pan, self.tilt = cfg.pan_center, cfg.tilt_center
            return Result(self.state, self.pan, self.tilt, candidates=dets)

        ax, ay = self.filter.predict(cfg.lead_s, cfg.max_lead_px)
        ax = max(0.0, min(cfg.frame_w - 1.0, ax))
        ay = max(0.0, min(cfg.frame_h - 1.0, ay))
        pan, tilt = self.mapper.map(ax, ay)
        pan = max(cfg.pan_min, min(cfg.pan_max, pan))
        tilt = max(cfg.tilt_min, min(cfg.tilt_max, tilt))
        # Ölü bölge: kameradaki birkaç piksellik gürültü servoya gitmesin. Hedef gerçekten
        # yer değiştirince (deadband'i aşınca) yeni açıya geçilir; yoksa servo kıpırdamaz.
        if abs(pan - self.pan) >= cfg.servo_deadband_deg:
            self.pan = pan
        if abs(tilt - self.tilt) >= cfg.servo_deadband_deg:
            self.tilt = tilt

        err = max(abs(self.pan - self.servo_pan), abs(self.tilt - self.servo_tilt))
        if self.state == State.KILIT:  # histerezis
            self.state = State.KILIT if err < 2 * cfg.lock_angle_deg else State.TAKIP
        else:
            locked = now - self.first_seen >= cfg.lock_time_s and err < cfg.lock_angle_deg
            self.state = State.KILIT if locked else State.TAKIP

        dist = self._distance(det, sensor_cm)
        laser_ok = self.detector.name != "INSAN" or cfg.laser_on_person
        return Result(self.state, self.pan, self.tilt, int(round(self.filter.x)), int(round(self.filter.y)),
                      -1 if dist is None else int(round(dist)), self.cam_cm, laser_ok, err, det, dets)


# =====================================================================
#  ARAYÜZ: kamera görüntüsü + sağda bilgi paneli
# =====================================================================
WIN = "Hedef Takip"
PANEL_W = 340
# BGR renkler
GREEN, RED, YELLOW, WHITE = (60, 210, 60), (60, 60, 240), (40, 210, 250), (245, 245, 245)
GRAY, DIM, PANEL_BG, LINE = (175, 175, 175), (110, 110, 110), (34, 30, 28), (70, 64, 60)
STATE_TEXT = {State.ARAMA: ("HEDEF YOK", GREEN), State.TAKIP: ("TAKİP", YELLOW),
              State.KILIT: ("KİLİTLENDİ", RED), State.SERVIS: ("SERVİS", WHITE)}
MODES = [("1", "RENK", "Renk", "kırmızı / yeşil / mavi ya da görüntüden"),
         ("2", "ARUCO", "ArUco", "basılı etiket, en doğru mesafe"),
         ("3", "INSAN", "İnsan", "ayakta kişi, lazer kapalı"),
         ("4", "HAREKET", "Hareket", "kıpırdayan her şey"),
         ("0", "MANUEL", "Manuel", "W A S D ile servoları gezdir")]
KEYS = [("V", "Ateş: lazer 3 kez vurur"),
        ("P", "Arduino portu seç / bağlan"),
        ("U", "Arduino'ya kodu yükle"),
        ("H", "Bağlantı şemasını aç"),
        ("C", "Kalibrasyon (lazeri 9 noktada ölçer)"),
        ("X", "Kalibrasyonu sil"),
        ("K", "Odak ölçümü (ArUco 100 cm'de)"),
        ("L", "Lazeri aç / kapat"),
        ("M", "Buzzer'ı sustur / aç"),
        ("Boşluk", "Acil durdur / devam"),
        ("F", "Tam ekran aç / kapat"),
        ("Q", "Çıkış")]


class Painter:
    """Türkçe karakterli yazı için Pillow; çizgiler OpenCV ile, yazılar sonra tek seferde."""

    def __init__(self):
        self._fonts = {}
        self.ops = []
        self.scale, self.ox, self.oy = 1.0, 0, 0   # büyütülmüş pencerede yazılar bu ölçekle, keskin çizilir

    def font(self, size, bold=False):
        key = (size, bold)
        if key not in self._fonts:
            names = (["segoeuib.ttf", "arialbd.ttf", "DejaVuSans-Bold.ttf"] if bold
                     else ["segoeui.ttf", "arial.ttf", "DejaVuSans.ttf"])
            dirs = [os.path.join(os.environ.get("WINDIR", r"C:\Windows"), "Fonts"),
                    "/usr/share/fonts/truetype/dejavu", "/Library/Fonts", "/System/Library/Fonts/Supplemental"]
            f = None
            for n in names:
                for d in dirs:
                    if os.path.exists(os.path.join(d, n)):
                        f = ImageFont.truetype(os.path.join(d, n), size)
                        break
                if f:
                    break
            if f is None:
                try:
                    f = ImageFont.load_default(size)
                except TypeError:
                    f = ImageFont.load_default()
            self._fonts[key] = f
        return self._fonts[key]

    def text(self, xy, s, color=WHITE, size=15, bold=False, shadow=False, anchor="la"):
        self.ops.append((xy, s, color, size, bold, shadow, anchor))

    def width(self, s, size=15, bold=False):
        return self.font(size, bold).getlength(s)

    def flush(self, canvas):
        if not self.ops:
            return
        img = Image.fromarray(np.ascontiguousarray(canvas[:, :, ::-1]))
        d = ImageDraw.Draw(img)
        k, ox, oy = self.scale, self.ox, self.oy
        for (x, y), s, color, size, bold, shadow, anchor in self.ops:
            d.text((ox + x * k, oy + y * k), s, fill=color[::-1], font=self.font(max(6, round(size * k)), bold),
                   anchor=anchor, stroke_width=max(1, round(2 * k)) if shadow else 0, stroke_fill=(0, 0, 0))
        canvas[:] = np.asarray(img)[:, :, ::-1]
        self.ops.clear()


def draw_camera(frame, res, ui, p):
    """Kamera görüntüsünün üstüne hedef kutusu, nişan artısı ve kısa durum."""
    for d in res.candidates:
        x, y, bw, bh = d.box
        cv2.rectangle(frame, (x, y), (x + bw, y + bh), GRAY, 1)
    if res.det is not None:
        x, y, bw, bh = res.det.box
        color = STATE_TEXT[res.state][1]
        cv2.rectangle(frame, (x, y), (x + bw, y + bh), color, 2)
        cv2.drawMarker(frame, (res.x, res.y), (0, 0, 0), cv2.MARKER_CROSS, 24, 4)
        cv2.drawMarker(frame, (res.x, res.y), WHITE, cv2.MARKER_CROSS, 22, 2)
        p.text((x, max(2, y - 22)), res.det.label, color, 15, True, True)
    label, color = ("DURDURULDU", WHITE) if ui["paused"] else STATE_TEXT[res.state]
    if ui.get("firing"):
        label, color = "ATEŞ!", RED
    p.text((12, 8), label, color, 26, True, True)
    if ui["message"]:
        p.text((frame.shape[1] // 2, frame.shape[0] - 30), ui["message"], YELLOW, 18, True, True, "mm")
    up = ui.get("upload")
    if up and not ui.get("port_box"):
        w = frame.shape[1]
        cv2.rectangle(frame, (40, 60), (w - 40, 84), (0, 0, 0), -1)
        cv2.rectangle(frame, (42, 62), (42 + int((w - 84) * up["frac"]), 82), GREEN, -1)
        p.text((w // 2, 98), f"Arduino'ya kod yükleniyor: {up['msg']}", WHITE, 15, True, True, "mt")


def draw_panel(canvas, x0, ui, res, p):
    """Sağdaki bilgi kutusu. Tıklanabilir mod satırlarının konumlarını döndürür."""
    h = canvas.shape[0]
    cv2.rectangle(canvas, (x0, 0), (x0 + PANEL_W, h), PANEL_BG, -1)
    cv2.line(canvas, (x0, 0), (x0, h), LINE, 1)
    L = x0 + 16
    y = 10
    p.text((L, y), "HEDEF TAKİP", WHITE, 20, True)

    # Durum + sanal LED'ler (Arduino'daki LED'lerin ekrandaki eşi)
    y += 34
    label, color = ("DURDURULDU", WHITE) if ui["paused"] else STATE_TEXT[res.state]
    p.text((L, y), label, color, 22, True)
    blink = int(time.monotonic() * 6) % 2 == 0
    green_on = res.state == State.ARAMA and not ui["paused"]
    red_on = res.state == State.KILIT or (res.state == State.TAKIP and blink)
    for i, (on, c) in enumerate([(green_on, GREEN), (red_on, RED)]):
        cx = x0 + PANEL_W - 70 + i * 40
        cv2.circle(canvas, (cx, y + 13), 10, c if on else DIM, -1)

    # Hedef bilgileri (LCD'de görünenler)
    y += 52
    tracking = res.state in (State.TAKIP, State.KILIT)
    dist = f"{res.dist_cm} cm" if res.dist_cm >= 0 else "---"
    src = []
    if res.cam_cm is not None and tracking:
        src.append(f"kamera {res.cam_cm:.0f}")
    if ui["sensor_cm"] is not None:
        src.append(f"sensör {ui['sensor_cm']}")
    rows = [("Koordinat", f"X {res.x}   Y {res.y}" if tracking else "---"),
            ("Mesafe", dist + (f"  ({', '.join(src)})" if src else "")),
            ("Servo", f"Pan {res.pan:.1f}°   Tilt {res.tilt:.1f}°"),
            ("Bağlantı", ui["link"]),
            ("Kalibrasyon", "yapıldı" if ui["calibrated"] else "YOK  (C ile yap)"),
            ("Lazer / Ses", ("AÇIK" if ui["laser_on"] else "kapalı") + " / " + ("kapalı" if ui["mute"] else "açık")),
            ("Hız", f"{ui['fps']:.0f} FPS")]
    rects = []
    for k, v in rows:
        if k == "Bağlantı":
            v = v + "  (P)"
            rects.append(((x0, y - 2, x0 + PANEL_W, y + 18), "p"))
        p.text((L, y), k, GRAY, 13)
        vc = YELLOW if (k == "Kalibrasyon" and not ui["calibrated"]) or (k == "Bağlantı" and ui["sim"]) else WHITE
        p.text((L + 92, y), v, vc, 13, k == "Mesafe")
        y += 20

    # Modlar
    y += 8
    cv2.line(canvas, (L, y), (x0 + PANEL_W - 16, y), LINE, 1)
    y += 8
    p.text((L, y), "MODLAR  (tuşa bas ya da tıkla)", GRAY, 12, True)
    y += 20
    for key, mode, title, desc in MODES:
        active = ui["mode"] == mode
        if active:
            cv2.rectangle(canvas, (x0 + 8, y - 3), (x0 + PANEL_W - 8, y + 31), (70, 55, 30), -1)
        cv2.rectangle(canvas, (L, y), (L + 22, y + 22), YELLOW if active else LINE, -1 if active else 1)
        p.text((L + 11, y + 11), key, (20, 20, 20) if active else WHITE, 14, True, anchor="mm")
        p.text((L + 32, y - 1), title, WHITE, 14, True)
        p.text((L + 32, y + 16), desc, GRAY if not active else (220, 220, 220), 12)
        rects.append(((x0, y - 3, x0 + PANEL_W, y + 31), key))
        y += 35

    # Tuşlar
    y += 2
    cv2.line(canvas, (L, y), (x0 + PANEL_W - 16, y), LINE, 1)
    y += 8
    p.text((L, y), "TUŞLAR", GRAY, 12, True)
    y += 20
    for key, desc in KEYS:
        p.text((L, y), key, YELLOW, 13, True)
        p.text((L + 62, y), desc, WHITE, 13)
        y += 18
    return rects


def draw_loupe(frame, pos, patch, under, p):
    """Damlalık: imleç çevresinin 6 kat büyütülmüş görüntüsü ve altındaki rengin örneği."""
    x, y = pos
    h, w = frame.shape[:2]
    big = cv2.resize(patch, (patch.shape[1] * 6, patch.shape[0] * 6), interpolation=cv2.INTER_NEAREST)
    bh, bw = big.shape[:2]
    lx = x + 24 if x + 24 + bw < w else x - 24 - bw   # büyüteç imlecin yanında, kenardan taşmadan
    ly = min(max(0, y - bh // 2), h - bh - 34)
    frame[ly:ly + bh, lx:lx + bw] = big
    cv2.rectangle(frame, (lx - 1, ly - 1), (lx + bw, ly + bh), WHITE, 1)
    cx, cy = lx + bw // 2, ly + bh // 2
    cv2.rectangle(frame, (cx - 3, cy - 3), (cx + 3, cy + 3), (0, 0, 0), 1)
    cv2.rectangle(frame, (lx, ly + bh + 4), (lx + bw, ly + bh + 30), under, -1)
    cv2.rectangle(frame, (lx - 1, ly + bh + 3), (lx + bw, ly + bh + 31), WHITE, 1)
    cv2.circle(frame, (x, y), 9, (0, 0, 0), 3)
    cv2.circle(frame, (x, y), 9, WHITE, 1)
    p.text((lx + bw // 2, ly + bh + 17), "tıkla: seç", WHITE, 12, True, True, "mm")


def draw_color_bar(c, y0, ui, under, p):
    """Kameranın altında renk seçim şeridi: 3 hazır renk + görüntüden seçme aracı."""
    L = 16
    p.text((L, y0 + 10), "TAKİP EDİLECEK RENK", GRAY, 12, True)
    # seçili renk
    cv2.rectangle(c, (L, y0 + 32), (L + 46, y0 + 78), ui["color_bgr"], -1)
    cv2.rectangle(c, (L, y0 + 32), (L + 46, y0 + 78), WHITE, 1)
    p.text((L + 56, y0 + 36), ui["color_name"], WHITE, 16, True)
    p.text((L + 56, y0 + 58), "şu an takip edilen", GRAY, 12)

    buttons = [("r", "Kırmızı", (40, 40, 220)), ("g", "Yeşil", (50, 180, 50)), ("b", "Mavi", (220, 110, 30)),
               ("t", "Görüntüden seç", None)]
    rects = []
    x = 200
    for key, label, col in buttons:
        w = 80 if col else 150
        active = (ui["picker"] if key == "t" else ui["color_name"] == label)
        cv2.rectangle(c, (x, y0 + 30), (x + w, y0 + 80), (70, 55, 30) if active else (45, 42, 40), -1)
        cv2.rectangle(c, (x, y0 + 30), (x + w, y0 + 80), YELLOW if active else LINE, 2 if active else 1)
        if col:
            cv2.circle(c, (x + 16, y0 + 55), 8, col, -1)
            p.text((x + 30, y0 + 45), label, WHITE, 13, True)
            p.text((x + 30, y0 + 62), f"tuş {key.upper()}", GRAY, 11)
        else:
            cv2.circle(c, (x + 16, y0 + 55), 8, under if under else (90, 90, 90), -1)
            cv2.circle(c, (x + 16, y0 + 55), 8, WHITE, 1)
            p.text((x + 30, y0 + 45), label, WHITE, 13, True)
            p.text((x + 30, y0 + 62), "tuş T", GRAY, 11)
        rects.append(((x, y0 + 30, x + w, y0 + 80), key))
        x += w + 8
    if ui["picker"]:
        hint = "Damlalık açık: fareyi hedefin üstüne getir, büyüteçte rengi gör, tıklayınca seçilir.  ESC / T: kapat"
    else:
        hint = "Hazır renge tıkla ya da hedefin rengi farklıysa \"Görüntüden seç\" ile görüntüden al."
    p.text((L, y0 + 96), hint, YELLOW if ui["picker"] else GRAY, 12)
    p.text((L, y0 + 118), "Arduino yoksa sistem simülasyonda çalışır: servo, lazer ve LED komutları sadece ekranda görünür.", DIM, 12)
    return rects


def draw_port_box(c, fw, fh, ui, hover, p):
    """Kamera görüntüsünün üstünde Arduino port seçme kutusu. Tıklanabilir alanları döndürür."""
    ports = ui["ports"]
    up = ui.get("upload")
    logs = ui.get("log", [])[-8:]
    w, row = 520, 40
    h = 120 + max(1, len(ports)) * row + 52 + (44 if up else 0) + 30 + 16 * max(1, len(logs))
    x0, y0 = (fw - w) // 2, max(10, (fh - h) // 2)
    roi = c[y0:y0 + h, x0:x0 + w]
    roi[:] = (roi * 0.15 + np.array(PANEL_BG) * 0.85).astype(np.uint8)
    cv2.rectangle(c, (x0, y0), (x0 + w, y0 + h), YELLOW, 2)
    p.text((x0 + 18, y0 + 14), "ARDUINO PORTU", WHITE, 18, True)
    p.text((x0 + 18, y0 + 40), f"Şu an: {ui['link']}", YELLOW if ui["sim"] else GREEN, 13, True)
    p.text((x0 + w - 18, y0 + 16), "ESC / P: kapat", GRAY, 12, anchor="ra")
    rects = []

    def button(bx, by, bw, bh, key, color=LINE):
        hot = hover is not None and bx <= hover[0] <= bx + bw and by <= hover[1] <= by + bh
        cv2.rectangle(c, (bx, by), (bx + bw, by + bh), (70, 55, 30) if hot else (45, 42, 40), -1)
        cv2.rectangle(c, (bx, by), (bx + bw, by + bh), YELLOW if hot else color, 1)
        rects.append(((bx, by, bx + bw, by + bh), key))

    y = y0 + 66
    p.text((x0 + 18, y), "Bulunan portlar (bağlanmak için tıkla):", GRAY, 12, True)
    y += 22
    current = ui.get("port")
    if not ports:
        p.text((x0 + 18, y + 8), "Hiç port yok. Arduino'yu USB ile tak, sonra Yenile'ye bas.", YELLOW, 13)
        y += row
    for i, (dev, desc, ard) in enumerate(ports):
        button(x0 + 14, y, w - 28 - 98, row - 6, f"port:{dev}", GREEN if dev == current else LINE)
        p.text((x0 + 26, y + 6), dev, GREEN if dev == current else WHITE, 15, True)
        p.text((x0 + 100, y + 8), desc[:30], WHITE, 13)
        tag = "bağlı" if dev == current else ("Arduino olabilir" if ard else "")
        if tag:
            p.text((x0 + w - 26 - 98, y + 9), tag, GREEN if dev == current else YELLOW, 11, True, anchor="ra")
        button(x0 + w - 14 - 92, y, 92, row - 6, f"flash:{dev}")
        p.text((x0 + w - 14 - 46, y + (row - 6) // 2), "Kod yükle", WHITE, 12, True, anchor="mm")
        y += row
    y += 8
    bw = (w - 28 - 16) // 3
    for j, (key, label) in enumerate((("port:auto", "Otomatik bul"), ("port:refresh", "Yenile"),
                                      ("port:sim", "Simülasyon"))):
        bx = x0 + 14 + j * (bw + 8)
        button(bx, y, bw, 34, key)
        p.text((bx + bw // 2, y + 17), label, WHITE, 13, True, anchor="mm")
    y += 44
    if up:  # yükleme ilerlemesi
        cv2.rectangle(c, (x0 + 14, y), (x0 + w - 14, y + 18), LINE, 1)
        cv2.rectangle(c, (x0 + 15, y + 1), (x0 + 15 + int((w - 30) * up["frac"]), y + 17), GREEN, -1)
        p.text((x0 + 18, y + 22), f"{up['port']}: {up['msg']}  %{up['frac'] * 100:.0f}", YELLOW, 12, True)
        y += 44
    cv2.line(c, (x0 + 14, y), (x0 + w - 14, y), LINE, 1)
    p.text((x0 + 18, y + 6), "GÜNLÜK", GRAY, 11, True)
    y += 24
    if not logs:
        p.text((x0 + 18, y), "henüz mesaj yok", DIM, 11)
    for line in logs:
        col = RED if ("başarısız" in line or "hata" in line.lower() or "cevap yok" in line or "açılamadı" in line) else (
            GREEN if ("hazır" in line or "yüklendi" in line or "bağlandı" in line.lower()) else GRAY)
        p.text((x0 + 18, y), line[:78], col, 11)
        y += 16
    return rects


class Screen:
    """Pencere: solda kamera, sağda panel. Fare tıklamalarını kamera / panel diye ayırır."""

    def __init__(self, cfg, headless=False):
        self.cfg = cfg
        self.headless = headless
        self.p = Painter()
        self.click = None          # kameraya tıklanan nokta
        self.mode_click = None     # panelde / renk şeridinde tıklanan tuş
        self.hover = None          # fare kamera görüntüsünün üstündeyse konumu
        self._rects = []
        self.port_box_open = False
        self.win_size = None       # pencerenin gerçek boyutu; arayüz bu boyutta yeniden çizilir (bulanık olmasın)
        h = max(cfg.frame_h, 700)
        self.canvas = np.zeros((h, cfg.frame_w + PANEL_W, 3), np.uint8)
        if not headless:
            # Büyütülebilir pencere: köşeden çekilir, ekranı kapla düğmesi çalışır, F ile tam ekran.
            cv2.namedWindow(WIN, cv2.WINDOW_NORMAL | cv2.WINDOW_FREERATIO | cv2.WINDOW_GUI_NORMAL)
            cv2.resizeWindow(WIN, self.canvas.shape[1], self.canvas.shape[0])
            cv2.setMouseCallback(WIN, self._on_mouse)

    def toggle_fullscreen(self):
        if self.headless:
            return
        full = cv2.getWindowProperty(WIN, cv2.WND_PROP_FULLSCREEN) == cv2.WINDOW_FULLSCREEN
        cv2.setWindowProperty(WIN, cv2.WND_PROP_FULLSCREEN, cv2.WINDOW_NORMAL if full else cv2.WINDOW_FULLSCREEN)

    def _on_mouse(self, ev, x, y, *_):
        p = self.p  # pencere koordinatını temel (980x660) arayüz koordinatına çevir
        x, y = int((x - p.ox) / p.scale), int((y - p.oy) / p.scale)
        if ev == cv2.EVENT_MOUSEMOVE:
            self.hover = (x, y) if x < self.cfg.frame_w and y < self.cfg.frame_h else None
            return
        if ev != cv2.EVENT_LBUTTONDOWN:
            return
        for (x1, y1, x2, y2), key in self._rects:   # önce butonlar (port kutusu kameranın üstünde)
            if x1 <= x <= x2 and y1 <= y <= y2:
                self.mode_click = key
                return
        if x < self.cfg.frame_w and y < self.cfg.frame_h:
            if not self.port_box_open:  # port kutusu açıkken görüntüye tıklama renk seçmesin
                self.click = (x, y)

    def render(self, frame, res, ui):
        c = self.canvas
        c[:] = (20, 20, 20)
        color_mode = ui["mode"] == "RENK"
        picking = color_mode and ui.get("picker") and self.hover is not None
        if picking:  # damlalık: imlecin altındaki rengi çizimlerden ÖNCE oku
            hx, hy = self.hover
            r = 10
            patch = frame[max(0, hy - r):hy + r + 1, max(0, hx - r):hx + r + 1].copy()
            under = tuple(int(v) for v in frame[hy, hx])
        draw_camera(frame, res, ui, self.p)
        if picking:
            draw_loupe(frame, (hx, hy), patch, under, self.p)
        c[:frame.shape[0], :frame.shape[1]] = frame
        self._rects = draw_panel(c, self.cfg.frame_w, ui, res, self.p)
        self.port_box_open = bool(ui.get("port_box"))
        if self.port_box_open:
            self._rects = draw_port_box(c, frame.shape[1], frame.shape[0], ui, self.hover, self.p) + self._rects
        y0 = frame.shape[0]
        if color_mode:
            self._rects += draw_color_bar(c, y0, ui, under if picking else None, self.p)
        elif c.shape[0] > y0:  # kameranın altındaki boşluğa kısa ipucu
            self.p.text((16, y0 + 14), "Renk modunda (1) takip edilecek renk burada seçilir.", GRAY, 13)
            self.p.text((16, y0 + 36), "Arduino yoksa sistem simülasyonda çalışır: servo, lazer ve LED komutları sadece ekranda görünür.", DIM, 12)
        out = self._fit(c)
        self.p.flush(out)
        return out

    def _fit(self, c):
        """Çizimi pencere boyutuna büyüt; yazılar sonra bu boyutta çizildiği için keskin kalır."""
        H, W = c.shape[:2]
        if not self.win_size:
            self.p.scale, self.p.ox, self.p.oy = 1.0, 0, 0
            return c
        ow, oh = self.win_size
        k = min(ow / W, oh / H)
        sw, sh = max(1, round(W * k)), max(1, round(H * k))
        out = np.full((oh, ow, 3), 20, np.uint8)
        ox, oy = (ow - sw) // 2, (oh - sh) // 2
        out[oy:oy + sh, ox:ox + sw] = cv2.resize(c, (sw, sh), interpolation=cv2.INTER_CUBIC if k > 1 else cv2.INTER_AREA)
        self.p.scale, self.p.ox, self.p.oy = k, ox, oy
        return out

    def show(self, canvas):
        if self.headless:
            return -1
        cv2.imshow(WIN, canvas)
        key = cv2.waitKey(1)
        try:  # pencere büyütüldüyse bir sonraki kare o boyutta çizilir
            _, _, w, h = cv2.getWindowImageRect(WIN)
            H, W = self.canvas.shape[:2]
            self.win_size = None if (w < 200 or h < 150 or (w, h) == (W, H)) else (w, h)
        except cv2.error:
            pass
        return key


# =====================================================================
#  KAMERA, KALİBRASYON, ANA DÖNGÜ
# =====================================================================
class Camera:
    def __init__(self, cfg, video=None):
        self.video = video
        if video:
            self.cap = cv2.VideoCapture(video)
        else:
            backend = cv2.CAP_DSHOW if sys.platform == "win32" else cv2.CAP_ANY
            self.cap = cv2.VideoCapture(cfg.camera_index, backend)
            self.cap.set(cv2.CAP_PROP_FRAME_WIDTH, cfg.frame_w)
            self.cap.set(cv2.CAP_PROP_FRAME_HEIGHT, cfg.frame_h)
            self.cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
        if not self.cap.isOpened():
            raise SystemExit("Kamera acilamadi. Baska bir program kamerayi kullaniyor olabilir;"
                             " baska kamera icin: --camera 1")
        self.size = (cfg.frame_w, cfg.frame_h)

    def read(self):
        ok, frame = self.cap.read()
        if not ok and self.video:
            self.cap.set(cv2.CAP_PROP_POS_FRAMES, 0)
            ok, frame = self.cap.read()
        if not ok:
            return None
        if (frame.shape[1], frame.shape[0]) != self.size:
            frame = cv2.resize(frame, self.size)
        return frame


def run_calibration(cam, link, mapper, cfg, present, get_click):
    """Lazeri 3x3 açı ızgarasında gezdirir, noktayı kamerada bulur, eşlemeyi öğrenir.

    present(view, satırlar) görüntüyü gösterip basılan tuşu döndürür; get_click() son tıklamayı verir.
    Lazerin düştüğü yüzey kameranın görüş alanında ve sahne hareketsiz olmalı.
    """
    points = []
    poses = [(cfg.pan_center + i * cfg.cal_span_pan, cfg.tilt_center + j * cfg.cal_span_tilt)
             for j in (-1, 0, 1) for i in (-1, 0, 1)]

    def hold(idx, pan, tilt, laser, seconds):
        flags = FLAG_MUTE | (FLAG_LASER if laser else 0)
        frames, end = [], time.monotonic() + seconds
        while time.monotonic() < end or len(frames) < 3:
            link.send(pan, tilt, State.SERVIS, flags, 0, 0, -1)
            f = cam.read()
            if f is None:
                continue
            frames = frames[-2:] + [f]
            view = f.copy()
            for (x, y, _, _) in points:
                cv2.circle(view, (int(x), int(y)), 6, GREEN, 2)
            if present(view, [f"KALİBRASYON {idx + 1}/9", "ESC: iptal"]) & 0xFF == 27:
                raise KeyboardInterrupt
        return np.mean(frames, axis=0).astype(np.uint8)

    try:
        for idx, (pan, tilt) in enumerate(poses):
            off = hold(idx, pan, tilt, False, 0.7)
            on = hold(idx, pan, tilt, True, 0.4)
            dot = find_laser_dot(off, on, cfg.cal_min_delta)
            if dot is None:  # otomatik bulunamadı: kullanıcı tıklasın ya da atlasın
                get_click()
                while dot is None:
                    link.send(pan, tilt, State.SERVIS, FLAG_MUTE | FLAG_LASER, 0, 0, -1)
                    view = cam.read()
                    if view is None:
                        continue
                    key = present(view, [f"KALİBRASYON {idx + 1}/9", "Nokta bulunamadı: lazer noktasına TIKLA",
                                         "N: bu noktayı atla   ESC: iptal"]) & 0xFF
                    if key == 27:
                        raise KeyboardInterrupt
                    if key in (ord("n"), ord("N")):
                        break
                    dot = get_click()
                if dot is None:
                    continue
            points.append((dot[0], dot[1], pan, tilt))
    except KeyboardInterrupt:
        return "Kalibrasyon iptal edildi"
    if len(points) < 4:
        return f"Kalibrasyon başarısız: sadece {len(points)} nokta bulundu"
    try:
        rms = mapper.fit(points)
    except ValueError as e:
        return f"Kalibrasyon reddedildi ({e}): lazer noktası yanlış bulunmuş. Sahne hareketsiz mi?"
    return f"Kalibrasyon tamam: {len(points)} nokta, hata {rms:.2f}°"


def connect_port(port, cfg):
    """port: 'COM5' gibi, None = otomatik bul. Açılamazsa SimLink döner."""
    port = port or find_port()
    if not port:
        log("Arduino bulunamadı, simülasyon modunda devam ediliyor")
        return SimLink("Arduino yok")
    log(f"{port} portuna bağlanılıyor")
    try:
        return SerialLink(port, cfg.baud)
    except Exception as e:
        log(f"{port} açılamadı: {e}")
        return SimLink(f"{port} açılamadı")


def open_link(args, cfg):
    if args.sim:
        return SimLink("--sim")
    return connect_port(args.port, cfg)


def main():
    ap = argparse.ArgumentParser(description="Hedef takip ve lazerle isaretleme")
    ap.add_argument("--port", help="Arduino seri portu (orn. COM5)")
    ap.add_argument("--sim", action="store_true", help="Arduino olmadan calis")
    ap.add_argument("--camera", type=int, help="kamera numarasi")
    ap.add_argument("--video", help="kamera yerine video dosyasi")
    ap.add_argument("--mode", default="1", choices=list("01234"), help="baslangic modu")
    ap.add_argument("--aruco-yaz", metavar="DOSYA", help="yazdirmak icin ArUco etiketi uret ve cik")
    ap.add_argument("--cikar", metavar="KLASOR", help="gomulu Arduino kodunu (.ino, .hex) ve baglanti semasini (.svg) klasore yaz")
    ap.add_argument("--yukle", metavar="PORT", help="arayuz acmadan Arduino'ya kodu yukle (orn. COM5, 'oto' = otomatik bul)")
    ap.add_argument("--headless", type=int, default=0, help=argparse.SUPPRESS)  # test: N kare, penceresiz
    args = ap.parse_args()

    if args.cikar:
        for path in export_files(args.cikar):
            print("yazildi:", path)
        return
    if args.yukle:
        port = find_port() if args.yukle.lower() == "oto" else args.yukle
        if not port:
            raise SystemExit("Arduino portu bulunamadi. Ornek: --yukle COM5")
        bar = lambda f, m: print(f"\r  [{'#' * int(f * 30):<30}] %{f * 100:3.0f}  {m:<40}", end="", flush=True)
        try:
            n = upload_firmware(port, parse_intel_hex(embedded("hex")), bar)
        except IOError as e:
            raise SystemExit(f"\nYukleme basarisiz: {e}")
        print(f"\nKod yuklendi: {n} bayt -> {port}")
        return
    if args.aruco_yaz:
        marker = cv2.aruco.generateImageMarker(cv2.aruco.getPredefinedDictionary(cv2.aruco.DICT_4X4_50), 0, 800)
        cv2.imwrite(args.aruco_yaz, cv2.copyMakeBorder(marker, 100, 100, 100, 100, cv2.BORDER_CONSTANT, value=255))
        print("ArUco etiketi yazildi:", args.aruco_yaz)
        return

    cfg = Config()
    if args.camera is not None:
        cfg.camera_index = args.camera
    store = Store(os.path.join(HERE, "kalibrasyon.json"))
    mapper = Mapper(cfg, store)
    detectors = {"1": ColorDetector(cfg, store.get("hsv_range"), store.get("color_name")), "2": ArucoDetector(cfg),
                 "3": PersonDetector(cfg), "4": MotionDetector(cfg)}
    print("Kamera aciliyor...")
    cam = Camera(cfg, args.video)
    link = open_link(args, cfg)
    screen = Screen(cfg, headless=bool(args.headless))

    mode = args.mode
    tracker = Tracker(cfg, mapper, detectors[mode if mode != "0" else "1"], store)
    man_pan, man_tilt = cfg.pan_center, cfg.tilt_center
    armed, mute, paused, picker = True, False, False, False
    ports = list_serial_ports()
    port_box = isinstance(link, SimLink) and not args.sim and not args.headless  # Arduino bulunamadıysa sor
    pending_port = None  # bir sonraki karede bağlanılacak port ("" = otomatik, "SIM")
    uploader = Uploader()
    fire_until = 0.0        # bu zamana kadar ATEŞ bayrağı gönderilir / ekranda "ATEŞ!" yazar
    fire_rearmed = True     # otomatik ateş: kilitten çıkınca tekrar kurulur
    last_reconnect = 0.0
    message, message_until = "", 0.0
    fps, last = 0.0, time.monotonic()
    res = Result(State.ARAMA, cfg.pan_center, cfg.tilt_center)

    def say(msg, seconds=3.0):
        nonlocal message, message_until
        message, message_until = msg, time.monotonic() + seconds
        print(msg)

    def ui_state(laser_on=False):
        sim = isinstance(link, SimLink)
        return {"paused": paused, "mode": "MANUEL" if mode == "0" else tracker.detector.name,
                "link": f"SİMÜLASYON ({link.reason})" if sim else link.name + ("" if link.firmware_ok else " (kod yok? U)"),
                "sim": sim, "port": None if sim else link.name, "log": list(LOG),
                "firing": time.monotonic() < fire_until,
                "upload": ({"frac": uploader.frac, "msg": uploader.msg, "port": uploader.port} if uploader.busy else None),
                "fps": fps, "calibrated": mapper.calibrated, "laser_on": laser_on, "mute": mute,
                "sensor_cm": link.sensor_cm, "message": message if time.monotonic() < message_until else "",
                "port_box": port_box, "ports": ports,
                "picker": picker, "color_name": detectors["1"].color_name, "color_bgr": detectors["1"].swatch_bgr()}

    def set_color(rng_name):
        store.set("hsv_range", list(detectors["1"].hsv_range))
        store.set("color_name", detectors["1"].color_name)
        tracker.set_detector(detectors["1"])
        say(f"Takip edilen renk: {rng_name}")

    def present_calibration(view, lines):
        st = Result(State.SERVIS, res.pan, res.tilt)
        canvas = screen.render(view, st, {**ui_state(True), "message": ""})
        for i, s in enumerate(lines):
            screen.p.text((14, 50 + i * 28), s, YELLOW, 20 if i == 0 else 16, i == 0, True)
        screen.p.flush(canvas)
        return screen.show(canvas)

    def switch_link(target):
        nonlocal link
        link.send(cfg.pan_center, cfg.tilt_center, State.ARAMA, 0, 0, 0, -1)
        link.close()
        if target == "SIM":
            link = SimLink("elle seçildi")
        else:
            link = connect_port(target or None, cfg)
        if isinstance(link, SimLink):
            say(f"Bağlanılamadı: {link.reason}" if target != "SIM" else "Simülasyon modu", 4.0)
        else:
            say(f"Arduino bağlandı: {link.name}", 4.0)

    def start_upload(port):
        nonlocal link
        if uploader.busy:
            return
        if not port:
            say("Hangi porta yükleneceği bulunamadı: kutudan portun yanındaki 'Kod yükle'ye basın", 5.0)
            return
        link.send(cfg.pan_center, cfg.tilt_center, State.ARAMA, 0, 0, 0, -1)
        link.close()  # port boşalsın
        link = SimLink("kod yükleniyor")
        uploader.start(port)

    def take_click():
        c, screen.click = screen.click, None
        return c

    if link.reason:
        say(f"Simülasyon modu: {link.reason}", 5.0)
    frames_left = args.headless
    try:
        while True:
            frame = cam.read()
            if frame is None:
                say("Kameradan görüntü alınamadı")
                time.sleep(0.1)
                if args.headless:
                    break
                continue
            now = time.monotonic()
            fps = 0.9 * fps + 0.1 / max(1e-3, now - last)
            last = now

            if screen.click and mode == "1":  # renk modunda tıklanan noktanın rengi hedef olur
                detectors["1"].pick(frame, *screen.click)
                set_color("görüntüden seçilen renk")
                picker = False
            screen.click = None

            if mode == "0":
                res = Result(State.SERVIS, man_pan, man_tilt, laser_ok=True)
            else:
                res = tracker.step(frame, now, link.sensor_cm)

            laser_on = armed and not paused and res.laser_ok and res.state != State.ARAMA
            if cfg.auto_fire_on_lock and mode != "0":
                if res.state == State.KILIT and fire_rearmed and laser_on:
                    fire_until, fire_rearmed = now + FIRE_SECONDS, False
                    say("ATEŞ! (otomatik, kilitlenince)", 1.5)
                elif res.state == State.ARAMA and now > fire_until:  # hedef kaybolunca tekrar kurulur
                    fire_rearmed = True
            firing = now < fire_until and laser_on
            flags = (FLAG_LASER if laser_on else 0) | (FLAG_MUTE if mute else 0) | (FLAG_FIRE if firing else 0)
            link.send(res.pan, res.tilt, State.ARAMA if paused else res.state, flags, res.x, res.y, res.dist_cm)

            key = screen.show(screen.render(frame, res, ui_state(laser_on)))
            if isinstance(link, SerialLink) and link.failed and pending_port is None and not uploader.busy:
                if now - last_reconnect > 2.0:  # USB koptuysa aynı porta kendiliğinden tekrar bağlan
                    last_reconnect = now
                    port = link.name
                    link.close()
                    if port in [d for d, _, _ in list_serial_ports()]:
                        switch_link(port)
                    else:
                        link = SimLink(f"{port} çıktı")
                        log(f"{port} artık görünmüyor (kablo çıktı). Takınca P ile bağlanın.")
                        port_box = True
            if uploader.result:  # yükleme bitti
                ok, text = uploader.result
                uploader.result = None
                say(text, 6.0)
                if ok:
                    pending_port = uploader.port  # yeni kodla hemen bağlan
                else:
                    link = SimLink("yükleme başarısız")
                    port_box = True
            if pending_port is not None:  # "Bağlanıyor" mesajı ekrana çıktıktan sonra bağlan
                switch_link(pending_port)
                pending_port = None
                port_box = isinstance(link, SimLink) and link.reason != "elle seçildi"
            if args.headless:
                frames_left -= 1
                if frames_left <= 0:
                    break
                continue

            if cv2.getWindowProperty(WIN, cv2.WND_PROP_VISIBLE) < 1:  # pencere X ile kapatıldı
                break
            key &= 0xFF
            ch = chr(key).lower() if key < 128 and key != 255 else ""
            if screen.mode_click:
                ch, screen.mode_click = screen.mode_click, None
            if ch.startswith("flash:"):
                start_upload(ch[6:])
                continue
            if ch == "u":
                start_upload(link.name if isinstance(link, SerialLink) else find_port(ports))
                continue
            if ch == "h":
                say("Bağlantı şeması tarayıcıda açıldı", 3.0)
                log("Şema açıldı: " + open_schema())
                continue
            if ch.startswith("port:"):
                cmd = ch[5:]
                if cmd == "refresh":
                    ports = list_serial_ports()
                    say(f"{len(ports)} port bulundu")
                else:
                    pending_port = {"auto": "", "sim": "SIM"}.get(cmd, cmd)
                    say("Bağlanıyor..." if cmd != "sim" else "Simülasyona geçiliyor", 8.0)
                continue
            if ch == "p":
                port_box = not port_box
                if port_box:
                    ports = list_serial_ports()
                continue
            if key == 27 and port_box:  # ESC önce açık kutuyu kapatır
                port_box = False
                continue
            if key == 27 and picker:  # ESC önce damlalığı kapatır
                picker = False
                continue
            if ch == "q" or key == 27:
                break
            if mode == "0" and ch and ch in "wasd":
                step = 5.0 if chr(key).isupper() else 1.0
                man_pan += {"a": step, "d": -step}.get(ch, 0.0)
                man_tilt += {"w": -step, "s": step}.get(ch, 0.0)
                man_pan = max(cfg.pan_min, min(cfg.pan_max, man_pan))
                man_tilt = max(cfg.tilt_min, min(cfg.tilt_max, man_tilt))
            elif ch and ch in "01234":
                mode = ch
                if mode != "0":
                    tracker.set_detector(detectors[mode])
                    if mode == "3" and not cfg.laser_on_person:
                        say("İnsan modu: lazer kapalı (göz güvenliği)")
            elif ch and ch in "rgb":  # hazır renkler (renk moduna da geçer)
                if mode != "1":
                    mode = "1"
                detectors["1"].use_preset(ch)
                picker = False
                set_color(detectors["1"].color_name)
            elif ch == "t":  # görüntüden renk seçme aracı (damlalık)
                if mode != "1":
                    mode = "1"
                    tracker.set_detector(detectors["1"])
                picker = not picker
            elif ch == "f":  # tam ekran
                screen.toggle_fullscreen()
            elif ch == "v":  # elle ateş
                if not armed or paused:
                    say("Ateş için lazer açık olmalı (L) ve sistem durdurulmamış olmalı", 3.0)
                elif res.state == State.ARAMA:
                    say("Ateş için önce hedef bulunmalı", 2.0)
                elif not res.laser_ok:
                    say("Bu modda lazer kapalı (göz güvenliği)", 2.5)
                else:
                    fire_until = time.monotonic() + FIRE_SECONDS
                    say("ATEŞ!", 1.5)
            elif ch == "l":
                armed = not armed
            elif ch == "m":
                mute = not mute
            elif ch == " ":
                paused = not paused
            elif ch == "c" and isinstance(link, SimLink):
                say("Kalibrasyon için Arduino gerekli (simülasyonda lazer yok)", 4.0)
            elif ch == "c":
                say(run_calibration(cam, link, mapper, cfg, present_calibration, take_click), 5.0)
                tracker.set_detector(tracker.detector)
            elif ch == "x":
                mapper.clear()
                say("Kalibrasyon silindi")
            elif ch == "k":
                if mode == "2" and res.det is not None:
                    f = res.det.size_px * 100.0 / cfg.aruco_size_cm
                    store.set("focal_px", f)
                    say(f"Odak ölçüldü: {f:.0f} piksel")
                else:
                    say("Odak ölçümü: ArUco modunda (2) etiketi 100 cm'de tutup K'ye basın")
    finally:
        link.send(cfg.pan_center, cfg.tilt_center, State.ARAMA, 0, 0, 0, -1)  # lazer kapalı, baş merkezde
        time.sleep(0.05)
        link.close()
        cv2.destroyAllWindows()


if __name__ == "__main__":
    try:
        main()
    except SystemExit as e:
        if isinstance(e.code, str):  # anlaşılır hata mesajı: pencere hemen kapanmasın
            print("\n" + e.code)
            input("\nKapatmak icin Enter'a basin...")
            sys.exit(1)
        raise
    except Exception:
        import traceback

        traceback.print_exc()
        input("\nBeklenmeyen hata. Kapatmak icin Enter'a basin...")
        sys.exit(1)
