# Steam Entegrasyonu (2D-106)

Oyunun Steamworks bağlantısı **GodotSteam GDExtension** ile kurulur ve tek bir servis
(`SteamService`, `scripts/autoloads/steam_service.gd`) üzerinden yönetilir.

## Seçilen sürüm

| | |
| --- | --- |
| Eklenti | GodotSteam GDExtension **4.24** |
| Steamworks SDK | 1.65 |
| Godot uyumu | 4.4 ve üstü (proje: 4.7.2) |
| Hedefler | Windows x86_64, Linux x86_64 (Steam Deck dahil), macOS (universal) |
| Kaynak | https://codeberg.org/godotsteam/godotsteam/releases/tag/v4.24-gde |
| Dosya | `godotsteam-4.24-gdextension-plugin-4.4.zip` (27 431 841 bayt) |
| SHA-256 | `d4358888959a03f4df0c71aafbcdca8f34b8cb9d4522aa5c8454f0e9e3debbf7` |

GDExtension seçildi çünkü stok Godot editörü ve dışa aktarma şablonlarıyla çalışır; GodotSteam'in
modül sürümü ise özel derlenmiş editör ve şablon gerektirir.

## Kurulum (yapıldı, 2026-12-09)

Zip'in içindeki `addons/godotsteam/` klasöründen yalnızca şunlar `2-dgame/addons/godotsteam/` altına alındı:

- `win64/`, `linux64/`, `osx/` (eklenti kütüphaneleri ve Steam API kütüphanesi),
- `license.md`, `readme.md`,
- `godotsteam.gdextension` — **yalnızca bu üç hedefi listeleyecek şekilde kısaltıldı**.

Bilerek alınmayanlar:

- `androidarm64/`, `linux32/`, `linuxarm64/`, `win32/`: hedef platform değil (yaklaşık 50 MB).
- `plugin.cfg`, `godotsteam_plugin.gd`, `editor/`: yalnızca editör içi güncelleyici. Steamworks işlevi
  için gerekmez; editör her açıldığında güncelleme sorgusu için ağ isteği yapar. Sürüm yükseltme
  aşağıdaki adımlarla elle yapılır.

Editörde etkinleştirilecek bir eklenti yoktur: `.gdextension` dosyası Godot tarafından kendiliğinden yüklenir.

### Sürüm yükseltme

1. Yeni zip'i aynı kaynaktan indir, SHA-256'sını not et.
2. Üç platform klasörünü ve `license.md` / `readme.md` dosyalarını değiştir; `godotsteam.gdextension`
   dosyasında kütüphane adları değiştiyse güncelle.
3. Bu belgedeki tabloyu ve `verify_steam_service.gd` içindeki `EXPECTED_VERSION` değerini güncelle.
4. `verify_steam_service.gd` testini çalıştır: servisin kullandığı yöntem ve sinyallerin yeni sürümde
   aynı imzayla durduğunu doğrular. GodotSteam'in uyumluluk kıran değişiklikleri eklentinin `readme.md`
   dosyasında listelenir.

## Yapılandırma

`data/steam/steam_config.json`:

| Anahtar | Varsayılan | Anlamı |
| --- | --- | --- |
| `enabled` | `true` | `false` ise Steam'e hiç dokunulmaz |
| `app_id` | `480` | Steam uygulama kimliği. **480, Valve'ın herkese açık test uygulamasıdır (Spacewar).** Mağaza kaydı alınınca gerçek kimlikle değiştirilmelidir. |
| `pause_on_overlay` | `true` | Overlay açılınca bölümde oyunu duraklat |

Uygulama kimliği başlatma çağrısına doğrudan verildiği için `steam_appid.txt` dosyası gerekmez ve
depoya konmamalıdır.

## Davranış ve ürün kararları

- **Yaşam döngüsü:** Servis açılışta `steamInitEx(app_id, false)` çağırır, her karede `run_callbacks()`
  işler, oyundan çıkarken `steamShutdown()` çağırır.
- **Steam yoksa: bağımsız mod.** Eklenti yüklü değilse, Steam istemcisi kapalıysa veya başlatma
  başarısız olursa oyun normal açılır; yalnızca bir uyarı satırı yazılır (`[Steam] Bağımsız mod: …`) ve
  Steam'e bağlı özellikler devre dışı kalır. Oyun açılmayı engellemez, oyuncuya pencere göstermez.
  Gerekçe: geliştirme, test ve Steam dışı dağıtım aynı derlemeyle çalışabilsin. Steam zorunlu
  kılınacaksa (yalnızca Steam'den açılabilen derleme) bu ayrı bir ürün kararıdır; o durumda başlatmadan
  önce `restartAppIfNecessary(app_id)` kullanılır.
- **Kimlik:** Kullanıcı adı ve Steam kimliği yalnızca başlatma başarılıysa okunur.
  `get_persona_name()` ve `get_steam_id()` Steam hazır değilken `""` ve `0` döner.
- **Overlay:** `overlay_toggled` sinyali dinlenir. Overlay bir bölüm oynanırken açılırsa oyun duraklatılır;
  kapanınca, duraklatmayı servis yaptıysa devam ettirilir. Oyuncu zaten duraklatmışsa veya menüdeyse
  dokunulmaz. Servis duraklatılmışken de çalışır, böylece kapanış olayı kaçmaz.
- **Steam istemcisi oyun açıkken kapanırsa** (`steam_shutdown`) oyun bağımsız modda sürer.
- **Başsız çalışma:** Testler ve içe aktarma gibi başsız (headless) çalışmalarda Steam başlatılmaz.
- **Diğer servisler:** Steam API nesnesine yalnızca `SteamService.get_api()` ile (Steam hazırken) erişilir;
  `shutting_down` sinyali Steam kapatılmadan hemen önce yayılır. Başarım ve istatistikler:
  `docs/steam_basarimlari.md`.
- **Kayıtlar (Steam Cloud):** Auto-Cloud ile eşitlenir; panel ayarları ve çakışma kuralı:
  `docs/steam_cloud.md`.

## Kullanılan API (4.24'e karşı doğrulandı)

| Çağrı | İmza |
| --- | --- |
| `steamInitEx` | `(app_id: int, embed_callbacks: bool) -> Dictionary` — `status` 0 = başarılı, `verbal` = açıklama |
| `run_callbacks` | `() -> void` |
| `steamShutdown` | `() -> void` |
| `getPersonaName` | `() -> String` |
| `getSteamID` | `() -> int` |
| sinyal `overlay_toggled` | `(active: bool, user_initiated: bool, app_id: int)` |
| sinyal `steam_shutdown` | `()` |

Başlatılmamış API'ye kimlik çağrısı yapmak eklentinin hata yazmasına yol açar
("User class not found, Steam may not be initialized"); servis bu çağrıları başlatma başarılı olmadan yapmaz.

## Doğrulama durumu

Doğrulandı:

- `verify_steam_service.gd` (başsız): kurulu sürüm ve imzalar, başarı yolu (sahte API ile), hata
  yolları, overlay duraklatma kuralları, kapanış, ve gerçek eklentiyle Steam kapalıyken kontrollü başarısızlık.
- Geliştirme akışı, Steam **kapalı**: oyun pencereli açıldı, tek uyarı satırı yazdı
  (`başlatılamadı (kod 2): … Steam is probably not running`), hatasız çalıştı ve kapandı.

Henüz doğrulanmadı (Steam istemcisi ve hesabı gerektirir):

- Geliştirme akışı, Steam **açık**: Steam'e giriş yapılmışken oyunu çalıştır; konsolda
  `[Steam] Hazır: uygulama 480` görünmeli ve Steam'de "Spacewar" oynuyor olarak görünmelisin.
- Overlay: oyun içinde Shift+Tab ile overlay'i aç; bölümdeysen oyun duraklamalı, kapatınca sürmeli.
- Paketlenmiş akış: bu makinede dışa aktarma şablonları kurulu olmadığı için derleme alınamadı.
  Dışa aktarımda Godot, `.gdextension` dosyasındaki bağımlılık listesinden `steam_api64.dll`
  (Linux'ta `libsteam_api.so`, macOS'ta `libsteam_api.dylib`) dosyasını çalıştırılabilirin yanına kopyalar;
  dışa aktarılan klasörde bu dosyanın bulunduğunu ve oyunun Steam açıkken `Hazır`, kapalıyken
  `Bağımsız mod` yazdığını kontrol et.
