<p align="right"><a href="README.md"><img src="docs/dil/tr-on.svg" height="30" alt="Türkçe"></a> <a href="README.en.md"><img src="docs/dil/en-off.svg" height="30" alt="English"></a></p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/kapak-dark.svg">
  <img src="docs/kapak-light.svg" alt="Hedef Takip. Kamera hedefi bulur, iki servo lazeri ona çevirir." width="100%">
</picture>

# Görüntü İşleme Tabanlı Hedef Takip ve Lazerle İşaretleme Sistemi

Sabit bir kamera hedefi görür, bilgisayar hedefin yerini bulur, Arduino iki servoyla lazeri hedefe çevirir.
LCD hedefin koordinatını, uzaklığını ve durumunu gösterir; LED'ler ve buzzer durumu bildirir.

## 1. Sistem nasıl çalışır

```mermaid
flowchart LR
    K[Kamera] -- USB --> B[Bilgisayar<br>Python + OpenCV]
    B -- "saniyede ~30 paket<br>USB seri, 115200" --> A[Arduino Uno]
    A --> S[Pan ve tilt servo]
    A --> Z[Lazer]
    A --> L[LED'ler, buzzer]
    A --> E[16x2 LCD]
    H[HC-SR04<br>isteğe bağlı] --> A
```

Bilgisayar her karede dört iş yapar: hedefi bulur (renk, ArUco, insan ya da hareket), konumu filtreleyip biraz ileriyi tahmin eder, pikseli kalibrasyonla servo açısına çevirir ve durumu belirler.

```mermaid
stateDiagram-v2
    [*] --> ARAMA
    ARAMA --> TAKIP: hedef görüldü
    TAKIP --> KILIT: 0,6 sn izlendi ve servo hedefe vardı
    KILIT --> TAKIP: hedef kaydı
    TAKIP --> ARAMA: hedef 0,4 sn görünmedi
    KILIT --> ARAMA: hedef 0,4 sn görünmedi
```

<p align="center"><img src="baglanti_semasi.svg" alt="Bağlantı şeması" width="90%"></p>

İş bölümü bilerek böyle: ağır iş (görüntü işleme, karar) bilgisayarda, zamanlaması hassas iş (servo darbesi,
LED/buzzer ritmi, LCD) Arduino'da. Arduino kendi başına karar vermez, sadece gelen paketi uygular;
tek istisna güvenlik: 1 saniye paket gelmezse lazeri kapatır ve başı merkeze alır.

### Durumlar

| Durum | Ne zaman | Yeşil LED | Kırmızı LED | Buzzer | Lazer | LCD |
|---|---|---|---|---|---|---|
| ARAMA | Hedef yok | Sabit yanar | Sönük | Sessiz | Kapalı | `HEDEF YOK` / `TARANIYOR...` |
| TAKIP | Hedef görüldü, servolar gidiyor | Sönük | Yanıp söner | Seyrek bip | Açık | `X:320 Y:240` / `150cm TAKIP` |
| KILIT | Hedef 0,6 sn'dir izleniyor ve servo hedefe varmış | Sönük | Sabit yanar | Hızlı, tiz bip | Açık | `X:320 Y:240` / `150cm KILITLENDI` |
| SERVIS | Manuel mod / kalibrasyon | Yanıp söner | Sönük | Sessiz | Komuta bağlı | `SERVIS MODU` / `P: 90 T: 90` |
| (bağlantı yok) | PC'den 1 sn paket gelmedi | Kısa çakar | Sönük | Sessiz | Kapalı | `BAGLANTI YOK` |

Hedef 0,4 saniye görünmezse kayıp sayılır; baş 2 saniye yerinde bekler, sonra merkeze döner.

## 2. Malzeme ve bağlantı

| Parça | Arduino pini | Not |
|---|---|---|
| Pan servo (X ekseni) | D8 (sinyal) | Besleme: **harici 5V** |
| Tilt servo (Y ekseni) | D9 (sinyal) | Besleme: **harici 5V** |
| Lazer modülü (3 uçlu: S, +, −) | D2 → S, + → harici 5V (üst + ray), − → GND (üst − ray) | Modülde + ucu yoksa (2 uçlu) sadece S ve − bağlanır |
| Buzzer | D7 → +, GND → − | Pasif ya da aktif, ikisi de çalışır |
| Yeşil LED | D5 | 220 Ω seri dirençle |
| Kırmızı LED | D6 | 220 Ω seri dirençle |
| 16x2 I2C LCD | A4 → SDA, A5 → SCL, VCC → Arduino 5V, GND | Adres `0x27`; yazı çıkmazsa `0x3F` |
| HC-SR04 (isteğe bağlı) | D4 → TRIG, D3 → ECHO, VCC/GND → harici 5V rayı | Pan-tilt başlığına, lazerle aynı yöne |

Pan D8 / tilt D9 / lazer D2, kartın ilk denendiği `hava_savunma.ino` ile aynı kablolamadır.
Şemada lazer başlıkta HC-SR04'ün sağında durur; böylece breadboard sırası Arduino pin sırasıyla aynıdır
ve kablolar birbirinin üstünden geçmez.

**Güç:** Servoları Arduino'nun 5V pininden beslemeyin; hareket ederken çektikleri akım kartı resetler,
LCD'yi bozar. Ayrı bir 5V / en az 2A kaynak kullanın, kaynağın GND'sini Arduino GND'siyle birleştirin
ve servo beslemesine 470–1000 µF kondansatör koyun.

Breadboard düzeni: **üst ray** harici 5V (+) ve GND (−): servolar, lazerin −'si, HC-SR04. **Alt ray** sadece GND:
buzzer ve LED'lerin dirençleri. İki rayın GND'si birbirine ve Arduino GND'sine bağlıdır. LCD Arduino'nun 5V'undan beslenir.

Kablo kablo bağlantı şeması programın içinde: arayüzde **H** tuşu tarayıcıda açar
(ya da `python hedef_takip.cmd --cikar klasor` ile `baglanti_semasi.svg` olarak dışarı yazılır).

**Yerleşim:** Lazerli pan-tilt başlığını kameranın hemen altına ya da üstüne, olabildiğince yakın koyun.
Aradaki mesafe ne kadar küçükse, kalibrasyon farklı uzaklıklardaki hedeflerde o kadar doğru kalır.

## 3. Kurulum

1. **Arduino kodu programın içinde**, Arduino IDE gerekmez. Arduino'yu USB ile takın, programı açın,
   port kutusunda kartın portunun yanındaki **Kod yükle**'ye basın (ya da `U`). İlerleme çubuğu ve
   GÜNLÜK'te ne olduğu görünür; yükleme ~5 sn sürer, bitince program karta kendisi bağlanır.
   Terminalden: `python hedef_takip.cmd --yukle COM5` (ya da `--yukle oto`).
   Açılışta kart kendini test eder: yeşil ve kırmızı sırayla yanar, lazer ve buzzer kısa çalışır,
   LCD'de `HEDEF TAKIP v1.0` yazar. Bunlardan biri olmuyorsa o parçanın kablosuna bakın.
   Kart bağlı ama cevap vermiyorsa GÜNLÜK'te "kodu yüklü değil olabilir" yazar: kod yükleyin.
   Arduino kodunu okumak / Arduino IDE'de değiştirmek için `python hedef_takip.cmd --cikar klasor`
   `hedef_takip.ino`'yu dışarı yazar.
2. **Bilgisayar:** `hedef_takip.cmd` dosyasına **çift tıklayın**. Önceden hiçbir şey kurmak gerekmez.
   - Dosya hem Windows komut dosyası hem Python programıdır. Bilgisayarda Python yoksa önce
     python.org'dan Python 3.12'yi indirir (~27 MB, indirme çubuğu görünür) ve yönetici izni istemeden
     sadece o kullanıcıya kurar (kurulum penceresinde ilerleme görünür, 1–2 dakika).
   - İlk açılışta program gerekli kütüphaneleri (OpenCV, NumPy, pyserial, Pillow; toplam ~80 MB) bu
     klasördeki `.venv` içine kendisi kurar. Siyah pencerede hangi paketin kurulduğu, indirme çubuğu
     (MB, hız) ve genel ilerleme (`[####----] 2/4`) anlık görünür. İnternet gerekir, 1–3 dakika sürer.
   - Kurulum bitince arayüz açılır. Sonraki açılışlarda kurulum atlanır, arayüz hemen gelir.
   - Arduino takılıysa kendisi bulur. Bulamazsa **port seçme kutusu** açılır: bilgisayardaki COM portları
     isimleriyle listelenir (ör. `COM5  Arduino Uno`, `COM3  USB-SERIAL CH340`), Arduino'ya benzeyenler
     işaretlenir. Porta tıklayınca bağlanır; **Otomatik bul**, **Yenile** (kabloyu sonradan taktıysanız) ve
     **Simülasyon** düğmeleri de vardır. Kutu sonra `P` tuşuyla ya da paneldeki Bağlantı satırına tıklayarak açılır.
   - Simülasyonda görüntü işleme çalışır, servo/lazer/LED komutları sadece ekranda görünür (panelde sarı yazar).
   - Klasör `.venv` ile birlikte başka bilgisayara kopyalanırsa program bozuk `.venv`'i fark edip yeniden kurar.
   - Terminalden de çalışır (Python kuruluysa):

   ```powershell
   python hedef_takip.cmd                  # normal açılış
   python hedef_takip.cmd --port COM5      # Arduino portunu elle ver
   python hedef_takip.cmd --sim            # Arduino olmadan
   python hedef_takip.cmd --camera 1       # harici USB kamera
   python hedef_takip.cmd --aruco-yaz etiket.png   # yazdırılacak ArUco etiketini üret
   python hedef_takip.cmd --yukle COM5     # arayüz açmadan Arduino'ya kodu yükle
   python hedef_takip.cmd --cikar dosyalar # Arduino kodu (.ino/.hex) ve şemayı (.svg) dışarı yaz
   ```

### Arayüz

Solda kamera görüntüsü (hedef kutusu ve nişan artısıyla), sağda bilgi kutusu:

- **Durum** (HEDEF YOK / TAKİP / KİLİTLENDİ) ve Arduino'daki yeşil/kırmızı LED'in ekrandaki eşi
- Hedef koordinatı, mesafe (kamera tahmini ve HC-SR04 değeri), servo açıları
- Bağlantı (COM portu ya da SİMÜLASYON; tıklayınca port kutusu açılır), kalibrasyon durumu, lazer/ses, FPS
- Modların ve tuşların listesi; etkin mod vurgulanır, modlara tıklayarak da geçilir

### Tuşlar

| Tuş | İşlev |
|---|---|
| `1` | Renk modu (top, balon). Kameranın altındaki şeritten renk seçilir |
| `R` / `G` / `B` | Hazır renk: kırmızı / yeşil / mavi |
| `T` | Görüntüden renk seçme (damlalık): büyüteçte rengi görüp hedefe tıklayın |
| `P` | Arduino portu seç / yeniden bağlan; kutuda her portun yanında **Kod yükle** ve altta GÜNLÜK var |
| `U` | Arduino'ya kodu yükle (bağlı ya da otomatik bulunan porta) |
| `H` | Bağlantı şemasını tarayıcıda aç |
| `2` | ArUco modu: basılı etiket (`python hedef_takip.cmd --aruco-yaz etiket.png` ile üretilir) |
| `3` | İnsan modu (lazer varsayılan kapalı, bkz. Güvenlik) |
| `4` | Hareket modu: kıpırdayan her şey |
| `0` | Manuel mod: `W A S D` ile servoları gezdir (Shift ile 5°'lik adım) |
| `C` | Otomatik kalibrasyon (Arduino bağlıyken; simülasyonda lazer olmadığı için çalışmaz), `X` kalibrasyonu sil |
| `K` | Odak ölçümü (mesafe doğruluğu için) |
| `V` | **Ateş:** lazer 3 kez vurur (buzzer da öter, LCD'de `ATES!`). Hedefe her yeni kilitlenişte bu otomatik de yapılır (`Config` → `auto_fire_on_lock`) |
| `L` / `M` | Lazeri aç-kapa / buzzer'ı sustur |
| `Boşluk` | Acil durdurma (lazer kapanır, takip durur) |
| `F` | Tam ekran aç / kapat (pencere köşeden çekilerek ya da ekranı kapla düğmesiyle de büyür) |
| `Q` | Çıkış |

## 4. İlk çalıştırma sırası

1. **Manuel mod (`0`)** ile servoları gezdirin. Lazer kameranın baktığı yönün ortasına bakarken ekranda
   yazan Pan/Tilt değerlerini `hedef_takip.cmd` içindeki `Config` bölümünde `pan_center` / `tilt_center`'a yazın. Başın
   mekanik olarak gidebildiği uç değerleri de `pan_min/max`, `tilt_min/max`'a yazın.
2. **Kalibrasyon (`C`)**: Sistemi düz bir duvara ya da perdeye, hedefin duracağı uzaklıktan baktırın.
   Program lazeri 9 noktaya sırayla götürür, her birinde lazeri söndürüp yakarak noktayı kamerada
   kendisi bulur ve pikselden açıya dönüşümü öğrenir. Bulamadığı noktada sizden noktaya tıklamanızı
   ister. Sonuç `kalibrasyon.json`'a kaydedilir (program kendisi oluşturur); kamera ya da başlık yerinden oynarsa tekrarlayın.
   Kalibrasyon sırasında sahne hareketsiz olmalı. Hatası 2°'yi geçen sonuç kaydedilmez, tekrar denemeniz istenir.
3. **Odak ölçümü (`K`)**: ArUco modunda (`2`) etiketi kameradan tam 100 cm uzakta tutup `K`'ye basın.
   Bundan sonra kameradan mesafe tahmini doğru çıkar. Etiketi bastıktan sonra siyah karenin kenarını
   cetvelle ölçüp `Config` bölümündeki `aruco_size_cm`'ye, topun/balonun çapını `color_target_cm`'ye yazın.
4. Takip titriyorsa `alpha`'yı düşürün; hedefin gerisinde kalıyorsa `lead_s`'yi artırın.

## 5. Mesafe ölçümü: hangi yöntem?

| Yöntem | Menzil | Görüş konisi | Artısı | Eksisi |
|---|---|---|---|---|
| **Kameradan tahmin** (şu an çalışıyor) | Kameranın gördüğü her yer | Yok | Ek parça yok; ArUco ile en doğru sonuç | Hedefin gerçek boyutu bilinmeli; hareket modunda çalışmaz |
| **HC-SR04** (kodda açık) | 2–400 cm | Geniş (~15°+) | Ucuz, basit, raporda "gerçek sensör" | Lazerin gösterdiği şeyi değil, konideki en yakın şeyi ölçer; küçük top/balonu 1–1,5 m'den sonra kaçırır; kumaş sesi emer |
| Sharp kızılötesi (GP2Y0A21 / A02) | 10–80 / 20–150 cm | Dar | Dar ışın | Menzil kısa, çıkışı doğrusal değil, yüzey rengine duyarlı |
| VL53L1X (lazer ToF) | ~4 m (iç mekân) | Ayarlanabilir, dar | I2C (LCD ile aynı iki kablo), küçük ve hafif | HC-SR04'ten pahalı |

**Seçilen:** İkisi birlikte. HC-SR04'ü pan-tilt başlığına, lazerle aynı yöne bakacak şekilde takın
(VCC → harici 5V, GND, TRIG → D4, ECHO → D3). Sensör geçerli ölçüm verdiğinde LCD'de o gösterilir (son 5
ölçümün ortancası), vermediğinde kamera tahminine düşülür; bilgisayar ekranında ikisi yan yana
görünür, raporda karşılaştırabilirsiniz. Hangisinin LCD'ye gideceği `Config` bölümündeki
`distance_source` ile seçilir (`auto` / `sensor` / `camera`). Sensör takılı değilken de sistem çalışır. Kızılötesi Sharp sensör
bu proje için uygun değil (menzili yetmez). Yeni sensör alınacaksa doğru seçim VL53L1X.

## 6. Güvenlik

- KY-008 lazer modülü göze doğrudan tutulmamalı. **İnsan modunda lazer varsayılan olarak kapalıdır**;
  servolar, LED'ler, buzzer ve LCD yine çalışır. Açmak için `Config` bölümünde `laser_on_person = True`
  (nişan noktası göğüstür, yüz değil). Sunumda insan takibini lazersiz göstermeniz önerilir.
- Arduino, bağlantı kopunca ya da hedef yokken lazeri kendiliğinden kapatır.
- `Boşluk` tuşu acil durdurmadır.

## 7. Haberleşme protokolü

PC → Arduino, her karede bir satır:

```
$<pan×10>,<tilt×10>,<durum>,<bayrak>,<x>,<y>,<mesafe_cm>*<XOR>\n
örnek: $900,875,2,1,320,240,150*33
```

- `durum`: 0 ARAMA, 1 TAKIP, 2 KILIT, 3 SERVIS
- `bayrak`: bit 0 lazer açık, bit 1 buzzer sessiz, bit 2 ateş (0→1 geçişinde lazer 220 ms aralıkla 3 kez vurur)
- `XOR`: `$` ile `*` arasındaki karakterlerin XOR'u (bozuk paket servoyu oynatmasın diye)

Arduino → PC: açılışta `R,HEDEFTAKIP,1`; HC-SR04 açıksa saniyede 10 kez `D,<cm>`.

## 8. Dosyalar

| Dosya | İçerik |
|---|---|
| `hedef_takip.cmd` | Projenin tamamı (Windows komut dosyası + Python programı, tek dosya): Python yoksa Python kurulumu, otomatik kütüphane kurulumu, ayarlar (`Config`), Arduino haberleşmesi, dört tespit yöntemi, takip ve durum makinesi, kalibrasyon, arayüz, Arduino'ya kod yükleyici. En altta gömülü olarak Arduino kodu (`FIRMWARE_INO`, okunabilir), derlenmiş hâli (.hex) ve bağlantı şeması (.svg) |
| `README.md` | Bu dosya |

Gömülü dosyalar `--cikar klasor` ile dışarı yazılır: `hedef_takip/hedef_takip.ino` (Arduino kodu: servo, lazer,
LED, buzzer, LCD, protokol, bekçi zamanlayıcı), `hedef_takip.hex`, `baglanti_semasi.svg`.
Arduino kodu Arduino IDE'de değiştirilirse, programdaki **Kod yükle** eski (gömülü) hâli yükler; değişen kodu
Arduino IDE'den yükleyin.

Program çalışırken kendisi şunları oluşturur: `.venv/` (kurulan kütüphaneler) ve `kalibrasyon.json`
(kalibrasyon, seçilen renk, odak ölçümü). İkisi de silinebilir; program gerekirse yeniden oluşturur.

## 9. Yapılacaklar sırası

1. Elektronik montaj, firmware yükleme, açılış testinin geçmesi
2. `--sim` ile kamerada dört tespit modunu deneme, hedef seçimi
3. Manuel modla servo yönü, merkez ve sınırların bulunması
4. Kalibrasyon ve ilk takip denemesi
5. Takip ayarı (titreme / gecikme), odak ölçümü
6. Mesafe sensörü kararı ve (istenirse) HC-SR04 montajı
7. Rapor ve sunum: kilitlenme süresi, nişan hatası, mesafe doğruluğu ölçümleri

## 10. Bilinen sınırlar

- Kalibrasyon yapıldığı uzaklıkta en doğrudur; hedef çok daha yakına ya da uzağa giderse lazer,
  kamera ile lazer arasındaki mesafe kadar kayabilir (paralaks).
- İnsan tespiti OpenCV'nin hazır HOG yöntemidir: ayakta ve gövdesi görünen kişide çalışır, oturan ya da
  yarısı görünen kişide zorlanır. Daha sağlam tespit gerekirse `hedef_takip.cmd`'ye YOLO tabanlı bir tespit sınıfı
  eklenebilir; diğer kodlar değişmez.
- "Kilit" kararı servonun tahmini konumuna dayanır; kamera lazer noktasının hedefe değdiğini ayrıca
  doğrulamaz.
